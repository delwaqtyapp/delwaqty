import 'dart:math';

/// Moves the image at [from] so it lands at [to] (both are indexes into the
/// current list). Returns a new list; out-of-range input returns it unchanged.
List<String> reorderImages(List<String> urls, int from, int to) {
  if (from == to ||
      from < 0 ||
      to < 0 ||
      from >= urls.length ||
      to >= urls.length) {
    return List<String>.of(urls);
  }
  final next = List<String>.of(urls);
  final moved = next.removeAt(from);
  next.insert(to, moved);
  return next;
}

/// Removes the image at [index]; the next one becomes the main image when the
/// first is removed.
List<String> removeImageAt(List<String> urls, int index) {
  if (index < 0 || index >= urls.length) return List<String>.of(urls);
  return [...urls]..removeAt(index);
}

/// Adds [added] to the end, dropping blanks and duplicates, never going past
/// [max]. Returns the new list.
List<String> appendImages(List<String> urls, List<String> added, int max) {
  final next = List<String>.of(urls);
  for (final u in added) {
    final t = u.trim();
    if (t.isEmpty || next.contains(t)) continue;
    if (next.length >= max) break;
    next.add(t);
  }
  return next;
}

/// Whether the gallery may be edited at all.
///
/// A new product has nothing saved to lose. An existing one may only be edited
/// once its gallery was read: otherwise the form is showing a placeholder and
/// any add, remove or reorder would replace the real gallery with it.
bool galleryEditable({required bool editing, required bool loaded}) =>
    !editing || loaded;

/// Whether the edit form should write the gallery back.
///
/// [loaded] is false when the saved gallery could not be read. Writing then
/// would replace a real gallery with whatever the form happens to be showing
/// (at best the single main image), so only an explicit edit - [dirty] - may
/// write in that state.
bool shouldWriteGallery({
  required bool dirty,
  required bool loaded,
  required List<String> images,
}) {
  if (dirty) return true;
  return loaded && images.isNotEmpty;
}

/// The order of a product save: the write, then [onCreated] if the write
/// created the product, then the gallery.
///
/// [onCreated] sits between the two on purpose. A product count is right the
/// moment the row exists, not the moment its images do. If the gallery throws
/// after a successful create, a retry is an edit (the id is already saved), so
/// anything that waited until after the gallery would never run for this
/// product and the cached count would stay wrong with no way back.
Future<void> saveProductThenGallery({
  required bool wasEditing,
  required Future<void> Function() write,
  required void Function() onCreated,
  required Future<void> Function() writeGallery,
}) async {
  await write();
  if (!wasEditing) onCreated();
  await writeGallery();
}

/// A random version-4 UUID, so a new product's id is known before it is saved
/// and its gallery can be written right after the insert.
String newProductId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
  return '${h(0)}${h(1)}${h(2)}${h(3)}-${h(4)}${h(5)}-${h(6)}${h(7)}-'
      '${h(8)}${h(9)}-${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
}
