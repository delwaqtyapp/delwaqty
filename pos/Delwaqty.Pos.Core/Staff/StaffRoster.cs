using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;

namespace Delwaqty.Pos.Core.Staff
{
    /// <summary>One person from the server's cashier_staff_pull. No secrets, no user id.</summary>
    public sealed class StaffMember
    {
        public string Id;
        public string Username;
        public string FullName;
        /// <summary>branch_manager | cashier | kitchen</summary>
        public string Role;
        public string BranchId;
        public bool IsActive;
        public bool MustChangePassword;
        /// <summary>Effective flags (role ceiling applied) as the server computed them.</summary>
        public Dictionary<string, bool> Flags = new Dictionary<string, bool>();

        /// <summary>
        /// Can this person be offered on the sign-in screen? A disabled person cannot
        /// sign in; the server refuses them too, this only keeps the list honest. A person
        /// who still has to change the first password IS offered: sign-in then routes them
        /// to the set-new-password step (they can do nothing else until it is done).
        /// </summary>
        public bool CanSignIn { get { return IsActive; } }

        public bool Can(string flag)
        {
            bool v;
            return Flags != null && Flags.TryGetValue(flag, out v) && v;
        }
    }

    /// <summary>The till's view of its shop's staff.</summary>
    public sealed class StaffRoster
    {
        public bool Enabled;
        public List<StaffMember> Members = new List<StaffMember>();
        public DateTimeOffset PulledAtUtc;

        public static readonly StaffRoster Empty = new StaffRoster();

        public StaffMember FindById(string id)
        {
            if (string.IsNullOrEmpty(id)) return null;
            foreach (var m in Members)
                if (string.Equals(m.Id, id, StringComparison.OrdinalIgnoreCase)) return m;
            return null;
        }

        /// <summary>The person behind a username, for the offline sign-in path: the same
        /// identifier the online login takes. Case-insensitive because a till types what a
        /// person remembers, not what the roster stored.</summary>
        public StaffMember FindByUsername(string username)
        {
            if (string.IsNullOrWhiteSpace(username)) return null;
            var wanted = username.Trim();
            foreach (var m in Members)
                if (string.Equals(m.Username, wanted, StringComparison.OrdinalIgnoreCase)) return m;
            return null;
        }

        public List<StaffMember> SignInCandidates()
        {
            var list = new List<StaffMember>();
            foreach (var m in Members) if (m.CanSignIn) list.Add(m);
            return list;
        }

        /// <summary>
        /// Parse the cashier_staff_pull answer. Never throws: a bad body yields null
        /// so the caller keeps its last good roster instead of forgetting it.
        /// </summary>
        public static StaffRoster Parse(string json, DateTimeOffset nowUtc)
        {
            if (string.IsNullOrWhiteSpace(json)) return null;
            try
            {
                using (var doc = JsonDocument.Parse(json))
                {
                    var root = doc.RootElement;
                    if (root.ValueKind != JsonValueKind.Object) return null;
                    var roster = new StaffRoster { PulledAtUtc = nowUtc };
                    JsonElement en;
                    roster.Enabled = root.TryGetProperty("enabled", out en) && en.ValueKind == JsonValueKind.True;
                    JsonElement arr;
                    if (!root.TryGetProperty("staff", out arr) || arr.ValueKind != JsonValueKind.Array) return null;
                    foreach (var el in arr.EnumerateArray())
                    {
                        if (el.ValueKind != JsonValueKind.Object) continue;
                        var m = new StaffMember
                        {
                            Id = Str(el, "id"),
                            Username = Str(el, "username"),
                            FullName = Str(el, "full_name"),
                            Role = Str(el, "role"),
                            BranchId = Str(el, "branch_id"),
                            IsActive = Bool(el, "is_active"),
                            MustChangePassword = Bool(el, "must_change_password"),
                        };
                        if (string.IsNullOrEmpty(m.Id) || string.IsNullOrEmpty(m.Username)) continue;
                        JsonElement flags;
                        if (el.TryGetProperty("flags", out flags) && flags.ValueKind == JsonValueKind.Object)
                        {
                            foreach (var p in flags.EnumerateObject())
                                if (p.Value.ValueKind == JsonValueKind.True) m.Flags[p.Name] = true;
                                else if (p.Value.ValueKind == JsonValueKind.False) m.Flags[p.Name] = false;
                        }
                        roster.Members.Add(m);
                    }
                    return roster;
                }
            }
            catch (JsonException) { return null; }
        }

        private static string Str(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
        }

        private static bool Bool(JsonElement el, string name)
        {
            JsonElement v;
            return el.TryGetProperty(name, out v) && v.ValueKind == JsonValueKind.True;
        }
    }

    /// <summary>
    /// Keeps the last good raw pull answer on disk so the sign-in screen and sale
    /// attribution work offline. Holds no secrets (the pull returns none), so it is
    /// a plain file under the merchant-scoped data directory.
    /// </summary>
    public sealed class StaffRosterCache
    {
        private readonly string _path;

        public StaffRosterCache(string dataDir)
        {
            _path = Path.Combine(dataDir, "staff-roster.json");
        }

        public void Save(string rawPullJson)
        {
            var tmp = _path + ".tmp";
            File.WriteAllText(tmp, rawPullJson ?? "");
            if (File.Exists(_path)) File.Delete(_path);
            File.Move(tmp, _path);
        }

        public StaffRoster Load()
        {
            try
            {
                if (!File.Exists(_path)) return null;
                return StaffRoster.Parse(File.ReadAllText(_path), File.GetLastWriteTimeUtc(_path));
            }
            catch (IOException) { return null; }
        }

        public void Clear()
        {
            try { if (File.Exists(_path)) File.Delete(_path); } catch (IOException) { }
        }
    }
}
