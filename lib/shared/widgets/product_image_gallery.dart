import 'package:flutter/material.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/edge_fade.dart';

/// Swipeable product photo gallery.
///
/// One image (or none) keeps the original single-image look: no pager, dots,
/// counter or thumbnails. Several images get a PageView with a counter, dots
/// and a thumbnail strip. Images decode at screen size at most (and thumbnails
/// at thumbnail size), so older 32-bit phones do not run out of memory.
class ProductImageGallery extends StatefulWidget {
  const ProductImageGallery({
    super.key,
    required this.urls,
    required this.height,
    required this.placeholder,
  });

  final List<String> urls;
  final double height;
  final WidgetBuilder placeholder;

  @override
  State<ProductImageGallery> createState() => _ProductImageGalleryState();
}

class _ProductImageGalleryState extends State<ProductImageGallery> {
  final PageController _controller = PageController();
  int _index = 0;

  @override
  void didUpdateWidget(covariant ProductImageGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.urls == widget.urls) return;
    final last = widget.urls.isEmpty ? 0 : widget.urls.length - 1;
    if (_index > last) {
      _index = last;
      if (_controller.hasClients) _controller.jumpToPage(_index);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int _decodeWidth(BuildContext context) {
    final mq = MediaQuery.of(context);
    return (mq.size.width * mq.devicePixelRatio).round().clamp(300, 1080);
  }

  Widget _image(BuildContext context, String url, {int? cacheWidth}) {
    return Image.network(
      url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: widget.height,
      cacheWidth: cacheWidth ?? _decodeWidth(context),
      gaplessPlayback: true,
      errorBuilder: (ctx, _, _) => widget.placeholder(ctx),
    );
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    if (urls.isEmpty) return widget.placeholder(context);
    if (urls.length == 1) return _image(context, urls.first);

    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          PageView.builder(
            key: const ValueKey('product-gallery-pager'),
            controller: _controller,
            itemCount: urls.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (ctx, i) => Semantics(
              label: l10n.productGalleryPhotoLabel(
                '${i + 1}',
                '${urls.length}',
              ),
              image: true,
              child: _image(ctx, urls[i]),
            ),
          ),
          PositionedDirectional(
            top: 12,
            start: 12,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                child: Text(
                  '${_index + 1} / ${urls.length}',
                  key: const ValueKey('product-gallery-counter'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 44,
                  child: EdgeFade(
                    child: ListView.separated(
                      key: const ValueKey('product-gallery-thumbs'),
                      scrollDirection: Axis.horizontal,
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: urls.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (ctx, i) => GestureDetector(
                        onTap: () => _controller.animateToPage(
                          i,
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                        ),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: i == _index
                                  ? scheme.primary
                                  : Colors.white,
                              width: 2,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.network(
                            urls[i],
                            fit: BoxFit.cover,
                            cacheWidth: 120,
                            errorBuilder: (_, _, _) => ColoredBox(
                              color: scheme.surfaceContainerHighest,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < urls.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: i == _index ? 20 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: i == _index
                              ? scheme.primary
                              : scheme.primary.withValues(alpha: 0.3),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
