/// Client-side size cap for image uploads, matching the public bucket limit
/// (profile-photos allows 5 MB).
const int maxUploadImageBytes = 5 * 1024 * 1024;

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
