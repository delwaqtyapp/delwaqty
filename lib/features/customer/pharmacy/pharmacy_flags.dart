/// Feature flag for the pharmacy directory entry points.
///
/// The directory is built and tested, but it cannot show anything yet: the
/// merchant type constraint does not admit pharmacy and no pharmacy merchant
/// row exists, so every entry point would open an empty screen. A drawer item
/// that opens nothing reads as a broken app, so the entry is gated and the
/// module, its routes and its screens stay exactly as they are.
///
/// Off unless the build defines `PHARMACY_DIRECTORY_ENABLED=true`. Turn it on
/// once the merchant type admits pharmacy and a pharmacy merchant exists:
///
///   flutter build apk --dart-define-from-file=.env.prod \
///     --dart-define=PHARMACY_DIRECTORY_ENABLED=true
abstract final class PharmacyFlags {
  static const bool directoryEntryEnabled = bool.fromEnvironment(
    'PHARMACY_DIRECTORY_ENABLED',
    defaultValue: false,
  );
}
