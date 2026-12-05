/// Everything the route screen needs to know about where its map comes from.
///
/// One object on purpose: the URL template, the attribution the licence
/// requires, the User-Agent the tile policy requires, and the key (empty
/// today). Switching provider is then a one-line change here, not a hunt
/// through the page.
///
/// The family trial runs on OpenStreetMap's own tiles, which need no account.
/// That is allowed at trial volume with attribution, a proper User-Agent and
/// ordinary caching. It is not allowed at captain scale, and it never allows
/// prefetching or offline downloads, so nothing here may be used to bulk
/// download tiles.
class RouteTileConfig {
  const RouteTileConfig({
    required this.urlTemplate,
    required this.attribution,
    required this.userAgent,
    required this.packageName,
    this.apiKey = '',
  });

  /// OpenStreetMap raster tiles, the current provider.
  static const RouteTileConfig openStreetMap = RouteTileConfig(
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    attribution: '© OpenStreetMap contributors',
    userAgent: 'DelwaqtyDriver/1.0 (com.delwaqty.driver)',
    packageName: 'com.delwaqty.driver',
  );

  final String urlTemplate;
  final String attribution;
  final String userAgent;
  final String packageName;

  /// Empty for a provider that needs no account.
  final String apiKey;

  bool get needsKey => apiKey.isNotEmpty;

  /// The template to hand the tile layer: the key is appended when the
  /// provider wants one, so a switch does not touch the page.
  String get resolvedUrlTemplate {
    if (!needsKey) return urlTemplate;
    final separator = urlTemplate.contains('?') ? '&' : '?';
    return '$urlTemplate${separator}key=$apiKey';
  }
}
