using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.Json;
using System.Threading.Tasks;

namespace Delwaqty.Pos.Core.Sync
{
    /// <summary>
    /// Flushes the outbox in dependency order (review #117).
    ///
    /// Server dedupes on (merchant_id, client_op_id) and on
    /// pos_sales.idempotency_key, so a retried push is safe; a 'duplicate'
    /// result is treated as synced.
    ///
    /// Ordering rules (review #117a/b/c):
    /// 1. Ops are processed strictly in CREATION ORDER. A shift_open is never
    ///    hoisted ahead of an earlier close or sale: with offline
    ///    openA/saleA/closeA/openB, openB is pushed only after closeA ran, so
    ///    B can never bind to (or be rejected for) the still-open A.
    /// 2. Each shift_open is pushed alone; its result carries 'shift_id',
    ///    recorded in the explicit local->server shift map (outbox id_map).
    ///    The server contract resolves duplicates by client_op_id; a result
    ///    WITHOUT a shift id (older server build) leaves the op QUEUED —
    ///    never synced, never attempt-bumped — until the server can answer.
    ///    There is no "adopt the currently open shift" fallback: mapping an
    ///    old shift's ops to whatever shift is open now corrupts the books.
    /// 3. A sale whose payload shift_id is a known local shift id is
    ///    rewritten to the mapped server id (and persisted via UpdatePayload)
    ///    BEFORE it is pushed — sales never again reach the server with a
    ///    null shift id just because they were made offline.
    /// 4. rpc:daily_close resolves its shift id through the same map and
    ///    runs only when every op enqueued before it synced: ANY failed or
    ///    blocked earlier op (this flush or still pending from a previous
    ///    one) blocks the close — a shift never closes with a missing sale.
    /// 5. An op whose dependency did not sync (shift_open/customer failed or
    ///    is unmapped) is BLOCKED: left pending without bumping attempts, to
    ///    be retried once the dependency lands.
    ///
    /// Two op families:
    /// - sync ops (sale, customer, ...) go through cashier_sync_push.
    /// - local "rpc:" ops (rpc:daily_close) are executed by this client
    ///   against their own RPC; never sent to sync_push.
    /// </summary>
    public sealed class SyncEngine
    {
        private readonly OutboxStore _store;
        private readonly SyncClient _client;
        private readonly string _merchantId;

        public SyncEngine(OutboxStore store, SyncClient client, string merchantId,
                          Sales.LocalSalesLog sales = null)
        {
            _store = store; _client = client; _merchantId = merchantId; _sales = sales;
        }

        /// <summary>
        /// The device's own sales journal, when the caller has one. A sale the server
        /// answers as a duplicate is marked there as booked-with-figures-unconfirmed,
        /// because the duplicate answer carries only the sale id. Null in callers that
        /// only exercise the queue; the marker is a statement about a sale, so a caller
        /// with no journal has nothing to mark.
        /// </summary>
        private readonly Sales.LocalSalesLog _sales;

        public sealed class OpFailure
        {
            public string OpId;
            public string Type;
            public string Reason;
        }

        public sealed class FlushResult
        {
            public int Sent;
            public int Synced;
            public int Failed;
            /// <summary>Ops left pending because a dependency has not synced yet.</summary>
            public int Blocked;
            /// <summary>Payment references and pictures the server accepted this pass (670).</summary>
            public int ProofsSent;
            public string Error;
            /// <summary>Lines whose price the server replaced with its own (review #26).</summary>
            public int RepricedLines;
            /// <summary>Lines the server could not price (kept the client price; quarantined).</summary>
            public int ClientPricedLines;
            /// <summary>Server sale ids whose commission the server could not
            /// record (no active rule, 631): the money gap stays invisible
            /// unless the till says so. Deduplicated.</summary>
            public readonly List<string> CommissionMissingSaleIds = new List<string>();
            /// <summary>(local sale op id, server-approved total) pairs whose
            /// server total differs from the till's — the server clamped the
            /// discount or repriced lines, and the journal must follow it.</summary>
            public readonly List<KeyValuePair<string, decimal>> AdjustedTotals = new List<KeyValuePair<string, decimal>>();
            /// <summary>Local op id per commission-less server sale id, when
            /// the sale's own result carried the flag (631): the journal's
            /// reference column shows the local op id, so the till can point
            /// at the invoice. Top-level-only entries have no local id.</summary>
            public readonly Dictionary<string, string> CommissionMissingOpIds =
                new Dictionary<string, string>();
            public readonly List<OpFailure> Failures = new List<OpFailure>();
            /// <summary>856: ops the server refused for good — out of the retry
            /// queue, kept with the server's reason so the owner can be told.</summary>
            public readonly List<OpFailure> Rejected = new List<OpFailure>();
            /// <summary>(local id, server id) pairs adopted this flush — the UI
            /// remaps its sales journal from these.</summary>
            public readonly List<KeyValuePair<string, string>> ResolvedShifts =
                new List<KeyValuePair<string, string>>();
        }

        public async Task<FlushResult> FlushAsync(int batchSize = 50)
        {
            var result = new FlushResult();
            var pending = _store.Pending(500);
            if (pending.Count == 0) return result;
            result.Sent = pending.Count;

            var failedIds = new HashSet<string>();
            // Shift opens that synced without yielding a server id, or failed:
            // their sales and closes must block, never push with a local id.
            var unresolvedShifts = new HashSet<string>();

            var pendingCustomerIds = new HashSet<string>(
                pending.Where(o => o.Type == "customer").Select(o => o.OpId));
            var pushable = new List<OutboxOp>();
            // A close that did not complete is a shift boundary: no LATER
            // shift_open may be pushed past it (review #117 follow-up) — the
            // server would bind the new open against a shift whose books are
            // still incomplete.
            var boundaryBlocked = false;

            // Strict creation order: no op is ever pushed ahead of an earlier
            // one it might depend on (review #117a).
            foreach (var op in pending)
            {
                if (op.Type == "shift_open")
                {
                    if (boundaryBlocked)
                    {
                        // Leave queued, unharmed; its sales/close block via
                        // unresolvedShifts like any unmapped shift.
                        result.Blocked++;
                        unresolvedShifts.Add(op.OpId);
                        continue;
                    }
                    await DrainPush(pushable, result, failedIds).ConfigureAwait(false);
                    await FlushShiftOpen(op, result, failedIds, unresolvedShifts).ConfigureAwait(false);
                    continue;
                }
                if (op.IsLocalRpc)
                {
                    await DrainPush(pushable, result, failedIds).ConfigureAwait(false);
                    var syncedBefore = result.Synced;
                    await FlushLocalRpc(op, result, failedIds, unresolvedShifts).ConfigureAwait(false);
                    // A close the server will refuse on every attempt is not a boundary:
                    // it leaves the queue below, so holding the next open behind it would
                    // hold it behind nothing, forever.
                    if (op.Type == "rpc:daily_close" && result.Synced == syncedBefore
                        && !result.Rejected.Any(x => x.OpId == op.OpId))
                        boundaryBlocked = true; // close failed or blocked
                    continue;
                }
                if (op.Type == "sale" || op.Type == "debt_payment")
                {
                    // Know the customer's fate before deciding: drain the
                    // batch so its push result is in (review #118 gating).
                    if (DependsOnPendingCustomer(op, pendingCustomerIds))
                        await DrainPush(pushable, result, failedIds).ConfigureAwait(false);
                    // Unconditional for BOTH sales and debt payments: a failed
                    // customer op blocks anything that references it.
                    if (CustomerDependencyFailed(op, failedIds))
                    {
                        result.Blocked++;
                        continue;
                    }
                    if (op.Type == "sale" &&
                        PrepareSale(op, unresolvedShifts) == DepAction.Block)
                    {
                        result.Blocked++;
                        continue;
                    }
                }
                pushable.Add(op);
                if (pushable.Count >= batchSize)
                    await DrainPush(pushable, result, failedIds).ConfigureAwait(false);
            }
            await DrainPush(pushable, result, failedIds).ConfigureAwait(false);
            // After the sales are in, the transfer references and pictures follow. A
            // failure here is not a sync failure: the rows stay queued for the next pass.
            try
            {
                result.ProofsSent = await PaymentProofSync
                    .FlushAsync(_client, _store.PaymentMeta, _merchantId).ConfigureAwait(false);
            }
            catch { }
            return result;
        }

        /// <summary>
        /// Push one shift_open alone and record its server id. A successful
        /// or duplicate result WITHOUT a shift id (crash after the server
        /// committed, before the map was saved; older server build) keeps the
        /// op queued — never adopted from an arbitrary open shift (#117b).
        /// </summary>
        /// <summary>
        /// Try one refused op again, once, and only that op. A flush sends everything queued;
        /// this sends the row the cashier picked and nothing else, so the answer on the screen
        /// is the answer to his press.
        ///
        /// The op keeps its id, which is the whole safety argument: the server answers a replay
        /// of a sale it already booked as a duplicate and books nothing. An op that was never
        /// refused, or one whose refusal was unconfirmed, is not retryable and nothing is sent -
        /// a close answered SHIFT_NOT_OPEN may have landed, and resending it would turn "I
        /// cannot tell whether this landed" into "try again".
        /// </summary>
        public async Task<FlushResult> ResendOneAsync(string opId)
        {
            var result = new FlushResult();
            // The row is NOT put back in the queue before the send. Clearing the refusal first
            // published the op as pending, and a flush running at that moment could pick it up
            // as well - two pushes for one press, or a NOT_RETRYABLE answer racing a send that
            // did go. It is sent from where it is: still refused, still out of the flush's
            // reach, and only the outcome changes its state.
            var op = _store.Get(opId);
            if (op == null || !_store.IsResendable(opId))
            {
                result.Error = PushRejection.NotRetryable;
                return result;
            }
            // The ordinary flush prepares a sale before pushing it: it rewrites a local shift
            // id to the server's and blocks a sale whose shift never synced. A resend went
            // straight to the wire without that, so a stale local id reached the server and
            // died on its ::uuid cast - a raw error that is not a refusal code, so the op
            // stayed queued and retried forever without saying why.
            PrepareSale(op, new HashSet<string>());
            // Remapped if the shift is known. If it is not, the payload may still be carrying
            // the LOCAL shift id, and the server would die on its ::uuid cast with an error that
            // is not a refusal code - queued forever and silent. The one case that can be told
            // apart from "a sale made online, which already carries a server id" is a shift_open
            // still sitting in the outbox under that same id: then the shift is not on the
            // server yet, and waiting is the answer.
            var shiftRef = ShiftIdOf(op);
            if (!string.IsNullOrEmpty(shiftRef) && _store.GetServerId("shift", shiftRef) == null)
            {
                var shiftOp = _store.Get(shiftRef);
                if (shiftOp != null && shiftOp.Type == "shift_open")
                {
                    result.Error = PushRejection.ShiftNotSynced;
                    result.Blocked++;
                    return result;
                }
            }
            // A requeued void ships only when the server confirms the prior reversal still
            // stands. The server is idempotent by SALE, so a double reversal is unreachable
            // through this path anyway - but sending a void for a sale that is already voided
            // produces a "replayed" that reads to the cashier as a second cancellation, and a
            // void for a sale that has returns would be refused after the round trip. One read
            // in the same call answers both, and a read that fails answers nothing: then the
            // void is not sent, because "I could not ask" is not proof.
            if (string.Equals(op.Type, "sale_void", System.StringComparison.Ordinal))
            {
                var saleRef = PushRejection.SaleOpIdOf(op.PayloadJson);
                if (string.IsNullOrEmpty(saleRef))
                {
                    result.Error = PushRejection.VoidStateUnknown;
                    return result;
                }
                string state;
                try
                {
                    state = await _client.SaleReturnable(_merchantId, saleRef).ConfigureAwait(false);
                }
                catch (Exception)
                {
                    result.Error = PushRejection.VoidStateUnknown;
                    return result;
                }
                using (var doc = System.Text.Json.JsonDocument.Parse(state))
                {
                    var root = doc.RootElement;
                    var ok = root.TryGetProperty("ok", out var okEl) && okEl.ValueKind == System.Text.Json.JsonValueKind.True;
                    var status = root.TryGetProperty("status", out var st) && st.ValueKind == System.Text.Json.JsonValueKind.String
                        ? st.GetString() : null;
                    decimal returned = 0;
                    if (root.TryGetProperty("returned_total", out var rt) && rt.ValueKind == System.Text.Json.JsonValueKind.Number)
                        returned = rt.GetDecimal();
                    var code = root.TryGetProperty("code", out var codeEl) && codeEl.ValueKind == System.Text.Json.JsonValueKind.String
                        ? codeEl.GetString() : null;
                    if (!ok && string.Equals(code, "SALE_NOT_FOUND", System.StringComparison.Ordinal))
                    {
                        // A definite answer, not an unknown one: the sale this void is for is
                        // not on the server. No retry can make it exist, so it must not be
                        // dressed up as "try again when the connection is back".
                        result.Error = PushRejection.VoidSaleNotOnServer;
                        return result;
                    }
                    if (!ok || string.IsNullOrEmpty(status))
                    {
                        result.Error = PushRejection.VoidStateUnknown;
                        return result;
                    }
                    if (string.Equals(status, "voided", System.StringComparison.Ordinal))
                    {
                        // The sale is already voided, which is the whole of what this op asked
                        // for. Retire it instead of refusing it: a refusal here is one the till
                        // cannot clear - there is no dismiss - so it would sit in the refused
                        // count and hold the shift open over a cancellation that is already
                        // done. Nothing is sent; the server would only answer "replayed".
                        _store.MarkSynced(op.OpId);
                        result.Synced++;
                        return result;
                    }
                    if (returned > 0)
                    {
                        result.Error = PushRejection.SaleHasReturns;
                        return result;
                    }
                }
            }
            await PushBatch(new List<OutboxOp> { op }, result, new HashSet<string>()).ConfigureAwait(false);
            return result;
        }

        /// <summary>
        /// A replay is answered with the sale id and nothing else, so the till cannot claim
        /// the server's figures match its own. This marks the sale "booked, figures not
        /// confirmed" - and clears it when a later answer does carry the figures, because
        /// that answer is exactly what the marker was waiting for.
        /// </summary>
        private void MarkReplay(string opId, JsonElement r, bool dup, bool ok)
        {
            var op = _store.Get(opId);
            if (op == null) return;
            if (op.Type == "sale" && dup)
            {
                _sales.SetFiguresUnconfirmed(opId, !r.TryGetProperty("total", out var t) || t.ValueKind != JsonValueKind.Number);
                return;
            }
            // A void answered as replayed means the sale was already voided when this push
            // landed - voided between the guard's read and the wire, or by another device.
            // The till must not call that settled: the reversal's figures were decided
            // without it seeing the answer. Same marker, not a second state.
            if (op.Type == "sale_void" && ok &&
                r.TryGetProperty("replayed", out var rep) && rep.ValueKind == JsonValueKind.True)
            {
                var saleRef = PushRejection.SaleOpIdOf(op.PayloadJson);
                if (!string.IsNullOrEmpty(saleRef)) _sales.SetFiguresUnconfirmed(saleRef, true);
            }
        }

        private async Task FlushShiftOpen(OutboxOp op, FlushResult result,
            HashSet<string> failedIds, HashSet<string> unresolvedShifts)
        {
            if (_store.GetServerId("shift", op.OpId) != null)
            {
                // Already mapped (e.g. map saved, op still pending): the push
                // itself dedupes server-side; just clear the queue entry.
                var pushed0 = await PushBatch(new List<OutboxOp> { op }, result, failedIds).ConfigureAwait(false);
                if (!pushed0) unresolvedShifts.Add(op.OpId);
                return;
            }
            var pushed = await PushBatch(new List<OutboxOp> { op }, result, failedIds).ConfigureAwait(false);
            if (!pushed) { unresolvedShifts.Add(op.OpId); return; }
            var serverId = _store.GetServerId("shift", op.OpId);
            if (serverId != null)
            {
                result.ResolvedShifts.Add(new KeyValuePair<string, string>(op.OpId, serverId));
                return;
            }
            // Pushed (or duplicate) but no server id in the result: keep the
            // op queued for the server build that resolves duplicates by
            // client_op_id (see docs/server-change-proposals-2026-11-23.md).
            _store.MarkUnsynced(op.OpId);
            result.Synced--;
            result.Blocked++;
            unresolvedShifts.Add(op.OpId);
        }

        private static bool DependsOnPendingCustomer(OutboxOp op, HashSet<string> pendingCustomerIds)
        {
            if (pendingCustomerIds.Count == 0) return false;
            using (var doc = JsonDocument.Parse(op.PayloadJson))
            {
                if (doc.RootElement.TryGetProperty("customer_id", out var c) &&
                    c.ValueKind == JsonValueKind.String)
                {
                    // True even when the customer op already failed: the
                    // caller must drain and THEN check CustomerDependencyFailed,
                    // never skip the check (review #118 gating follow-up).
                    return pendingCustomerIds.Contains(c.GetString());
                }
            }
            return false;
        }

        private enum DepAction { Ready, Block }

        /// <summary>
        /// Rewrite a sale's shift_id from the local id to the mapped server id
        /// before pushing; block when the shift has not synced (#117) or its
        /// deferred-payment customer op failed this flush (#118).
        /// </summary>
        private DepAction PrepareSale(OutboxOp op, HashSet<string> unresolvedShifts)
        {
            string shiftId = null;
            using (var doc = JsonDocument.Parse(op.PayloadJson))
            {
                if (doc.RootElement.TryGetProperty("shift_id", out var s) && s.ValueKind == JsonValueKind.String)
                    shiftId = s.GetString();
            }
            if (!string.IsNullOrEmpty(shiftId))
            {
                var mapped = _store.GetServerId("shift", shiftId);
                if (mapped != null)
                {
                    op.PayloadJson = SetJsonField(op.PayloadJson, "shift_id", mapped);
                    _store.UpdatePayload(op.OpId, op.PayloadJson);
                }
                else if (unresolvedShifts.Contains(shiftId))
                {
                    // The shift_open exists locally but never synced: pushing
                    // now would strand the sale with a bogus/null shift.
                    return DepAction.Block;
                }
                // Otherwise: already a server shift id (sale made online) — pass through.
            }
            return DepAction.Ready;
        }

        /// <summary>
        /// #118: a deferred sale / debt payment references the customer by the
        /// customer op's stable client id; when that op failed this flush the
        /// dependent op waits for the next one.
        /// </summary>
        private static bool CustomerDependencyFailed(OutboxOp op, HashSet<string> failedIds)
        {
            if (failedIds.Count == 0) return false;
            using (var doc = JsonDocument.Parse(op.PayloadJson))
            {
                if (doc.RootElement.TryGetProperty("customer_id", out var c) &&
                    c.ValueKind == JsonValueKind.String)
                    return failedIds.Contains(c.GetString());
            }
            return false;
        }

        private static string SetJsonField(string json, string field, string value)
        {
            using (var doc = JsonDocument.Parse(json))
            {
                var dict = new Dictionary<string, JsonElement>();
                foreach (var p in doc.RootElement.EnumerateObject()) dict[p.Name] = p.Value.Clone();
                using (var ms = new System.IO.MemoryStream())
                {
                    using (var w = new Utf8JsonWriter(ms))
                    {
                        w.WriteStartObject();
                        foreach (var kv in dict)
                        {
                            if (kv.Key == field) { w.WriteString(field, value); continue; }
                            w.WritePropertyName(kv.Key);
                            kv.Value.WriteTo(w);
                        }
                        if (!dict.ContainsKey(field)) w.WriteString(field, value);
                        w.WriteEndObject();
                    }
                    return System.Text.Encoding.UTF8.GetString(ms.ToArray());
                }
            }
        }

        private async Task DrainPush(List<OutboxOp> batch, FlushResult result, HashSet<string> failedIds)
        {
            if (batch.Count == 0) return;
            var copy = batch.ToList();
            batch.Clear();
            await PushBatch(copy, result, failedIds).ConfigureAwait(false);
        }

        /// <summary>The total the till computed for a sale op, from its payload — null when unreadable.</summary>
        private static decimal? ClientTotalOf(OutboxOp op)
        {
            try
            {
                using (var doc = JsonDocument.Parse(op.PayloadJson))
                {
                    if (doc.RootElement.TryGetProperty("total", out var t) && t.ValueKind == JsonValueKind.Number)
                        return t.GetDecimal();
                }
            }
            catch { }
            return null;
        }

        /// <summary>Add a sale id to a missing-list once: the same sale is
        /// flagged twice in one answer (its own result and the top level).</summary>
        private static void AddMissing(List<string> list, string id)
        {
            if (list == null || string.IsNullOrEmpty(id)) return;
            if (!list.Contains(id)) list.Add(id);
        }

        /// <summary>Push one batch; returns true when every op in it synced.</summary>
        private async Task<bool> PushBatch(List<OutboxOp> pushable, FlushResult result, HashSet<string> failedIds)
        {
            string response;
            try
            {
                var opsJson = "[" + string.Join(",", pushable.Select(o => o.ToWireJson())) + "]";
                response = await _client.PushOps(_merchantId, opsJson).ConfigureAwait(false);
            }
            catch (Exception ex)
            {
                foreach (var op in pushable) { _store.BumpAttempts(op.OpId); failedIds.Add(op.OpId); }
                result.Failed += pushable.Count;
                result.Error = ex.Message;
                return false;
            }

            var done = new HashSet<string>();
            var reasons = new Dictionary<string, string>(StringComparer.Ordinal);
            using (var doc = JsonDocument.Parse(response))
            {
                if (doc.RootElement.TryGetProperty("results", out var results))
                {
                    foreach (var r in results.EnumerateArray())
                    {
                        var ok = r.TryGetProperty("ok", out var okEl) && okEl.GetBoolean();
                        var dup = r.TryGetProperty("duplicate", out var dEl) && dEl.GetBoolean();
                        var opId = r.TryGetProperty("op_id", out var idEl) ? idEl.GetString() : null;
                        if (ok || dup)
                        {
                            if (opId != null) done.Add(opId);
                            if (opId != null && _sales != null) MarkReplay(opId, r, dup, ok);
                            // shift_open results carry the server shift id
                            // (migration 340) — feed the explicit shift map.
                            if (opId != null &&
                                r.TryGetProperty("shift_id", out var sid) &&
                                sid.ValueKind == JsonValueKind.String)
                            {
                                _store.SetServerId("shift", opId, sid.GetString());
                            }
                            if (r.TryGetProperty("repriced", out var rp) && rp.ValueKind == JsonValueKind.Number)
                                result.RepricedLines += rp.GetInt32();
                            if (r.TryGetProperty("client_priced", out var cp) && cp.ValueKind == JsonValueKind.Number)
                                result.ClientPricedLines += cp.GetInt32();
                            // A sale whose commission the server could not record
                            // is flagged on its own result too (631).
                            if (r.TryGetProperty("commission_missing", out var cm) && cm.ValueKind == JsonValueKind.True)
                            {
                                var saleSid = r.TryGetProperty("sale_id", out var sEl) && sEl.ValueKind == JsonValueKind.String
                                    ? sEl.GetString() : null;
                                if (!string.IsNullOrEmpty(saleSid))
                                {
                                    AddMissing(result.CommissionMissingSaleIds, saleSid);
                                    if (opId != null && !result.CommissionMissingOpIds.ContainsKey(saleSid))
                                        result.CommissionMissingOpIds[saleSid] = opId;
                                }
                            }
                            // The server returns its own approved total per sale:
                            // when it differs from the till's, the discount was
                            // clamped (or lines repriced) and the journal must
                            // follow the server, not the till.
                            if (r.TryGetProperty("total", out var tot) && tot.ValueKind == JsonValueKind.Number)
                            {
                                var op = pushable.FirstOrDefault(o => o.OpId == opId);
                                var clientTotal = op == null ? (decimal?)null : ClientTotalOf(op);
                                if (clientTotal.HasValue && Math.Abs(tot.GetDecimal() - clientTotal.Value) > 0.01m)
                                    result.AdjustedTotals.Add(new KeyValuePair<string, decimal>(opId, tot.GetDecimal()));
                            }
                        }
                        else if (opId != null)
                        {
                            var reason = r.TryGetProperty("reason", out var rr) ? rr.GetString() : "UNKNOWN";
                            reasons[opId] = reason;
                            result.Failures.Add(new OpFailure { OpId = opId, Reason = reason });
                        }
                    }
                }
                // The server also lists every commission-less sale at the top
                // level (631). Either shape alone is enough; both are read so
                // an older server answer still surfaces the gap.
                if (doc.RootElement.TryGetProperty("commission_missing", out var missing) &&
                    missing.ValueKind == JsonValueKind.Array)
                {
                    foreach (var id in missing.EnumerateArray())
                        if (id.ValueKind == JsonValueKind.String && !string.IsNullOrEmpty(id.GetString()))
                            AddMissing(result.CommissionMissingSaleIds, id.GetString());
                }
            }
            foreach (var op in pushable)
            {
                if (done.Contains(op.OpId))
                {
                    // A shift opening the cashier corrected while this push was in
                    // flight carries a figure the server never saw. Marking it
                    // synced would freeze the old float for good, so it stays queued
                    // (no attempt bump: it is waiting, not failing) and the next pass
                    // sends the corrected payload under the same op id.
                    if (op.Type == "shift_open" && _store.PayloadOf(op.OpId) != op.PayloadJson) continue;
                    _store.MarkSynced(op.OpId); result.Synced++;
                }
                else if (PushRejection.IsTerminal(op.Type, ReasonsOf(reasons, op.OpId)))
                {
                    // 856: the server answers this op the same way on every retry,
                    // so retrying is only a silent loop. The op leaves the queue
                    // with that answer recorded; it is not counted as a failure of
                    // this flush and it blocks nothing that depends on it.
                    var why = ReasonsOf(reasons, op.OpId);
                    // ...but a close answered SHIFT_NOT_OPEN may be a close the server
                    // already applied whose reply was lost. Same exit, different record:
                    // unconfirmed, never "refused".
                    if (PushRejection.IsUnconfirmed(op.Type, why))
                        _store.MarkUnconfirmed(op.OpId, why, DateTimeOffset.UtcNow);
                    else
                        _store.MarkRejected(op.OpId, why, DateTimeOffset.UtcNow);
                    result.Rejected.Add(new OpFailure { OpId = op.OpId, Type = op.Type, Reason = why });
                }
                else
                {
                    _store.BumpAttempts(op.OpId);
                    failedIds.Add(op.OpId);
                    result.Failed++;
                    if (!result.Failures.Any(f => f.OpId == op.OpId))
                        result.Failures.Add(new OpFailure { OpId = op.OpId, Type = op.Type, Reason = "NO_RESULT" });
                    else
                        result.Failures.First(f => f.OpId == op.OpId).Type = op.Type;
                }
            }
            // A rejected op is reported once, as rejected: leaving it in the failure
            // list too would double-count it on the till's status line.
            if (result.Rejected.Count > 0)
                result.Failures.RemoveAll(f => result.Rejected.Any(x => x.OpId == f.OpId));
            return pushable.All(o => done.Contains(o.OpId));
        }

        private static string ReasonsOf(Dictionary<string, string> reasons, string opId)
        {
            string r;
            return opId != null && reasons.TryGetValue(opId, out r) ? r : null;
        }

        private async Task FlushLocalRpc(OutboxOp op, FlushResult result,
            HashSet<string> failedIds, HashSet<string> unresolvedShifts)
        {
            try
            {
                string response;
                if (op.Type == "rpc:daily_close")
                {
                    string shiftId = null;
                    decimal closing = 0;
                    decimal? openingFloat = null;
                    using (var doc = JsonDocument.Parse(op.PayloadJson))
                    {
                        if (doc.RootElement.TryGetProperty("opening_float", out var of) &&
                            of.ValueKind == JsonValueKind.Number && of.TryGetDecimal(out var ofv))
                            openingFloat = ofv;
                        if (doc.RootElement.TryGetProperty("shift_id", out var s) && s.ValueKind == JsonValueKind.String)
                            shiftId = s.GetString();
                        if (doc.RootElement.TryGetProperty("closing_cash", out var c) && c.ValueKind == JsonValueKind.Number)
                            c.TryGetDecimal(out closing);
                    }
                    var rawShiftId = shiftId; // pre-map form, for the pending scan below
                    // #117: resolve a local shift id through the map; block the
                    // close when the shift never got a server id — closing by
                    // local id would fail server-side or close the wrong shift.
                    if (shiftId != null)
                    {
                        var mapped = _store.GetServerId("shift", shiftId);
                        if (mapped != null) shiftId = mapped;
                        else if (unresolvedShifts.Contains(shiftId) || failedIds.Contains(shiftId))
                        {
                            result.Blocked++;
                            return;
                        }
                        // Unmapped and not a known local op: already a server id
                        // (shift opened online) — pass through.
                    }
                    // #117c: a shift never closes with anything missing. Scan
                    // the still-pending ops enqueued BEFORE this close (strict
                    // creation order, so everything earlier was processed
                    // already — anything left pending failed this flush or a
                    // previous one): an unsynced customer op, or an unsynced
                    // sale/debt_payment of THIS shift, blocks the close. The
                    // close stays queued and retries next flush once the gaps
                    // land; ops of other shifts never deadlock it.
                    foreach (var p in _store.Pending(500))
                    {
                        if (p.OpId == op.OpId) break; // reached this close; newer ops don't count
                        if (p.Type == "customer") { result.Blocked++; return; }
                        if (p.Type == "sale" || p.Type == "debt_payment")
                        {
                            var ps = ShiftIdOf(p);
                            if (ps != null && (ps == shiftId || ps == rawShiftId))
                            {
                                result.Blocked++;
                                return;
                            }
                        }
                    }
                    response = await _client.DailyClose(_merchantId, shiftId, closing, openingFloat).ConfigureAwait(false);
                    using (var doc = JsonDocument.Parse(response))
                    {
                        if (doc.RootElement.TryGetProperty("ok", out var ok) && ok.GetBoolean())
                        {
                            _store.MarkSynced(op.OpId); result.Synced++;
                            return;
                        }
                        var reason = doc.RootElement.TryGetProperty("reason", out var r) ? r.GetString() : "UNKNOWN";
                        if (PushRejection.IsTerminal(op.Type, reason))
                        {
                            // 856's rule, applied to closes: an answer the server repeats
                            // forever leaves the queue with its reason recorded, so the
                            // owner is told and nothing waits behind it. Before this, a
                            // refused close retried on every flush and held the next
                            // shift_open - and every sale of that shift - off the wire.
                            // SHIFT_NOT_OPEN is recorded as unconfirmed, not refused: it is
                            // also what a close that DID land looks like once its reply is
                            // lost, and the till cannot tell the two apart.
                            if (PushRejection.IsUnconfirmed(op.Type, reason))
                                _store.MarkUnconfirmed(op.OpId, reason, DateTimeOffset.UtcNow);
                            else
                                _store.MarkRejected(op.OpId, reason, DateTimeOffset.UtcNow);
                            result.Rejected.Add(new OpFailure { OpId = op.OpId, Type = op.Type, Reason = reason });
                            return;
                        }
                        Fail(result, op, reason);
                        failedIds.Add(op.OpId);
                        return;
                    }
                }
                // Unknown local op: drop it rather than block the queue forever.
                _store.MarkSynced(op.OpId);
                result.Synced++;
            }
            catch (Exception ex)
            {
                Fail(result, op, ex.Message);
                failedIds.Add(op.OpId);
            }
        }

        private static string ShiftIdOf(OutboxOp op)
        {
            using (var doc = JsonDocument.Parse(op.PayloadJson))
            {
                if (doc.RootElement.TryGetProperty("shift_id", out var s) && s.ValueKind == JsonValueKind.String)
                    return s.GetString();
            }
            return null;
        }

        private void Fail(FlushResult result, OutboxOp op, string reason)
        {
            _store.BumpAttempts(op.OpId);
            result.Failed++;
            result.Failures.Add(new OpFailure { OpId = op.OpId, Type = op.Type, Reason = reason });
        }
    }
}
