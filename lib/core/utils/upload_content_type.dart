/// Client-side size cap for image uploads, matching the public bucket limit
/// (profile-photos allows 5 MB).
const int maxUploadImageBytes = 5 * 1024 * 1024;

/// Content type for a chat attachment, derived from the file extension.
///
/// The chat_attachments bucket allows exactly: image/png, image/jpeg,
/// image/webp, image/gif, video/mp4, video/webm, audio/mpeg, audio/mp4,
/// audio/x-m4a, audio/ogg, application/pdf, text/plain (migration 093).
/// application/octet-stream is NOT on that list: storage answers 415 and
/// the file never arrives (R4-04), so every chat upload must send one of
/// the types above. Returns null for anything else: the caller must refuse
/// the file instead of uploading it as octet-stream.
String? chatAttachmentContentType(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0 || fileName.length - dot > 6) return null;
  return switch (fileName.substring(dot).toLowerCase()) {
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.png' => 'image/png',
    '.webp' => 'image/webp',
    '.gif' => 'image/gif',
    '.mp4' => 'video/mp4',
    '.webm' => 'video/webm',
    '.mp3' => 'audio/mpeg',
    '.m4a' => 'audio/mp4',
    '.ogg' => 'audio/ogg',
    '.pdf' => 'application/pdf',
    '.txt' => 'text/plain',
    _ => null,
  };
}

/// Content type for a storage upload, derived from the file extension.
///
/// uploadBinary defaults to application/octet-stream, which private/public
/// buckets with an allowed-mime list refuse, so every upload must send an
/// explicit contentType. Only the image types the public buckets accept are
/// mapped; pass [allowPdf] for document buckets that also accept PDFs.
/// Returns null for anything else: the caller must reject the file.
String? uploadContentType(String fileName, {bool allowPdf = false}) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0 || fileName.length - dot > 6) return null;
  return switch (fileName.substring(dot).toLowerCase()) {
    '.jpg' || '.jpeg' => 'image/jpeg',
    '.png' => 'image/png',
    '.webp' => 'image/webp',
    '.pdf' when allowPdf => 'application/pdf',
    _ => null,
  };
}
