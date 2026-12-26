/// Which side of a chat a message is drawn on.
///
/// Two properties have to hold at once, and an id comparison alone cannot give
/// both:
///   1. a message written by ANOTHER admin never looks like the reader's own.
///      The users row of an admin is readable by every admin, so the resolved
///      role of such a message is always 'admin' - a role comparison would put
///      it on the reader's own side, with his colour and his read tick.
///   2. the owner answers support from the same account on both sides, so his
///      admin reply and his customer message carry the same sender id. The id
///      comparison puts them on one side in one colour, which is the defect he
///      reported on 2026-12-26.
///
/// The reader's own id settles (1). The message's OWN stored claim - its
/// sender_type / is_from_admin, never the sender's users row - settles which
/// of the reader's identities wrote it for (2): a message written from the
/// admin side belongs on the reader's own side only while he is in the admin
/// panel, and a customer-side message only while he is not.
/// Whether a message says it was written from the admin side.
///
/// The message's own claim decides: its sender_type / is_from_admin, never the
/// sender's users row. One exception, and it is the legacy row: a message that
/// carries no claim at all - empty sender_type, which is what rows written
/// before the claim existed look like - falls back to the resolved role, so an
/// old admin reply is not drawn as the peer's. The claim has been written by
/// every client since the chat redesign, so this path is rare, and falling back
/// keeps it wrong in no direction at all.
bool messageClaimsAdminSide({
  required bool isFromAdmin,
  required String senderType,
  required String resolvedRole,
}) {
  if (senderType.trim().isEmpty) return resolvedRole == 'admin';
  return isFromAdmin || senderType.trim() == 'admin';
}

bool isOwnChatBubble({
  required String messageSenderId,
  required String currentUserId,
  required bool messageFromAdminSide,
  required bool readerInAdminPanel,
}) {
  if (messageSenderId.isEmpty || currentUserId.isEmpty) return false;
  if (messageSenderId != currentUserId) return false;
  return messageFromAdminSide == readerInAdminPanel;
}
