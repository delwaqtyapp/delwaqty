import 'package:delwaqty/features/driver/domain/entities/driver_document.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the server requires from a captain right now.
///
/// Four states, because "we do not know" has two causes with opposite
/// consequences, and one of them must not dim a captain's submit button.
enum CaptainDocumentRule {
  /// The switch is off: the national ID is the only document required.
  identityOnly,

  /// The switch is on: the ID and both vehicle documents.
  vehicleRequired,

  /// The server answered and the column is not there: it predates 1317, and
  /// on that server both vehicle documents ARE required.
  unknown,

  /// The server did not answer at all: network, timeout, auth.
  ///
  /// Kept apart from [unknown] on purpose. A lost packet must not lock a
  /// captain out of signup, so this state leaves the decision to the server
  /// and to the refusal path rather than reading it as the stricter rule.
  readFailed,
}

/// Reads `platform_settings.require_captain_vehicle_documents` through the
/// narrow public view (1317).
///
/// This does not use `readPublicConfigValue`, which folds a Postgres error and
/// a socket error into the same null. Here the two must stay apart: an absent
/// column is a rule (three documents), a lost packet is not.
final captainDocumentRuleProvider = FutureProvider<CaptainDocumentRule>((
  ref,
) async {
  final client = Supabase.instance.client;
  try {
    final row = await client
        .from('platform_public_config')
        .select('require_captain_vehicle_documents')
        .eq('id', 'default')
        .maybeSingle();
    final value = row?['require_captain_vehicle_documents'];
    if (value is bool) {
      return value
          ? CaptainDocumentRule.vehicleRequired
          : CaptainDocumentRule.identityOnly;
    }
    return CaptainDocumentRule.unknown;
  } on PostgrestException {
    return CaptainDocumentRule.unknown;
  } catch (_) {
    return CaptainDocumentRule.readFailed;
  }
});

/// Whether the vehicle papers are shown as required on this screen.
/// Optional only when the server has said the switch is off.
///
/// Read together with [vehicleRequirementStated]: this answers which class to
/// print, not whether the screen may print one at all.
bool vehicleDocumentsShownAsRequired(CaptainDocumentRule rule) =>
    rule != CaptainDocumentRule.identityOnly;

/// Whether the screen may state a requirement class for the vehicle papers.
///
/// False only for [CaptainDocumentRule.readFailed], and for a reason the
/// screen cannot talk its way out of: in that state the Complete button stays
/// enabled (see [captainDocumentsSatisfied]), so badging both cards Required
/// would state a rule this screen does not enforce - two Required cards over a
/// button that finishes without them. Badging them Optional would be the
/// opposite lie: it would tell a captain to skip documents the server may
/// require. A failed read is not a statement about the rule, so the card
/// carries no badge and no hint, and the line under the button says the screen
/// will confirm at submit.
bool vehicleRequirementStated(CaptainDocumentRule rule) =>
    rule != CaptainDocumentRule.readFailed;

/// Whether what is on file satisfies the rule.
///
/// A failed read leaves the decision to the server, but only for the part it
/// could not read: a captain whose identity is known to be missing is dimmed
/// whatever the switch says.
///
/// This is the anti-lockout reading, and it is why [vehicleRequirementStated]
/// exists: the button may finish on a lost packet, so the screen must not
/// badge the vehicle papers as required while it does.
bool captainDocumentsSatisfied({
  required CaptainDocumentRule rule,
  required bool identityOnFile,
  required bool vehicleOnFile,
}) {
  if (!identityOnFile) return false;
  if (rule == CaptainDocumentRule.readFailed) return true;
  return rule == CaptainDocumentRule.identityOnly || vehicleOnFile;
}

/// Whether a document row satisfies the rule: on file and not expired.
/// The client mirror of `_driver_identity_on_file` and
/// `driver_application_documents_ready` (790, 1317): status pending or
/// verified, and no expiry or an expiry today or later.
bool isDocumentOnFile(List<DriverDocument> documents, String docType) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  for (final doc in documents) {
    if (doc.docType != docType) continue;
    if (doc.status != 'pending' && doc.status != 'verified') continue;
    final expires = doc.expiresAt;
    if (expires == null || !expires.isBefore(today)) return true;
  }
  return false;
}
