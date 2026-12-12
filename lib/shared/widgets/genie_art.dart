import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Every transparent genie illustration. The founder approved eight
/// scenes on 2026-12-11 (rate, delivery, door handover, carry order, cart,
/// empty state, order success, search empty); every kind points at the
/// closest approved scene, so no older genie art can appear anywhere.
enum GenieKind {
  scooter('assets/egypt/genie/scene_delivery.webp'),
  box('assets/egypt/genie/scene_carry_order.webp'),
  adminDashboard('assets/egypt/genie/scene_empty_state.webp'),
  adminReports('assets/egypt/genie/scene_empty_state.webp'),
  adminSettings('assets/egypt/genie/scene_empty_state.webp'),
  adminUsers('assets/egypt/genie/scene_empty_state.webp'),
  captainEarnings('assets/egypt/genie/scene_delivery.webp'),
  captainHub('assets/egypt/genie/scene_delivery.webp'),
  captainOffline('assets/egypt/genie/scene_empty_state.webp'),
  captainOnline('assets/egypt/genie/scene_delivery.webp'),
  captainVehicles('assets/egypt/genie/scene_delivery.webp'),
  emptyAddresses('assets/egypt/genie/scene_empty_state.webp'),
  emptyCart('assets/egypt/genie/scene_cart.webp'),
  emptyFavorites('assets/egypt/genie/scene_empty_state.webp'),
  emptyNotifications('assets/egypt/genie/scene_empty_state.webp'),
  emptyWallet('assets/egypt/genie/scene_empty_state.webp'),
  error('assets/egypt/genie/scene_search_empty.webp'),
  loaderBox('assets/egypt/genie/scene_carry_order.webp'),
  loaderLamp('assets/egypt/genie/scene_empty_state.webp'),
  loaderSpin('assets/egypt/genie/scene_empty_state.webp'),
  merchantInventory('assets/egypt/genie/scene_cart.webp'),
  merchantReviews('assets/egypt/genie/scene_rate.webp'),
  merchantStore('assets/egypt/genie/scene_carry_order.webp'),
  noInternet('assets/egypt/genie/scene_search_empty.webp'),
  orderDelivered('assets/egypt/genie/scene_door_handover.webp'),
  orderPlaced('assets/egypt/genie/scene_order_success.webp'),
  trackArrived('assets/egypt/genie/scene_delivery.webp'),
  trackDelivered('assets/egypt/genie/scene_door_handover.webp'),
  trackFound('assets/egypt/genie/scene_delivery.webp'),
  trackOnway('assets/egypt/genie/scene_delivery.webp'),
  trackSearching('assets/egypt/genie/scene_delivery.webp'),
  support('assets/egypt/genie/scene_empty_state.webp'),
  rewards('assets/egypt/genie/scene_order_success.webp'),
  suggestions('assets/egypt/genie/scene_empty_state.webp'),
  offers('assets/egypt/genie/scene_cart.webp'),
  bookings('assets/egypt/genie/scene_carry_order.webp'),
  gallery('assets/egypt/genie/scene_empty_state.webp'),
  complaints('assets/egypt/genie/scene_empty_state.webp'),
  banners('assets/egypt/genie/scene_empty_state.webp'),
  loginRequired('assets/egypt/genie/scene_empty_state.webp'),
  auditLog('assets/egypt/genie/scene_search_empty.webp'),
  escalations('assets/egypt/genie/scene_search_empty.webp'),
  verifyApproved('assets/egypt/genie/scene_order_success.webp'),
  verifyPending('assets/egypt/genie/scene_search_empty.webp'),
  searchEmpty('assets/egypt/genie/scene_search_empty.webp');

  const GenieKind(this.path);
  final String path;
}

/// Draws a genie inside a fixed square slot, so swapping it in for an icon
/// of the same size never moves anything around it.
class GenieArt extends StatelessWidget {
  const GenieArt({
    super.key,
    required this.kind,
    required this.size,
    this.artSize,
  });

  final GenieKind kind;
  final double size;

  /// Paint the art larger than its layout slot: the slot (and so the
  /// layout) stays [size], the art overflows into the padding around it.
  final double? artSize;

  static String pathOf(GenieKind kind) => kind.path;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: OverflowBox(
          minWidth: 0,
          minHeight: 0,
          maxWidth: artSize ?? size,
          maxHeight: artSize ?? size,
          child: Image.asset(
            kind.path,
            width: artSize ?? size,
            height: artSize ?? size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// Full-page loading genie: a gentle bob in a fixed square slot. Used where
/// a page shows a bare centred spinner while its first data loads.
class GenieLoader extends StatefulWidget {
  const GenieLoader({
    super.key,
    this.kind = GenieKind.loaderLamp,
    this.size = 72,
  });

  final GenieKind kind;
  final double size;

  @override
  State<GenieLoader> createState() => _GenieLoaderState();
}

class _GenieLoaderState extends State<GenieLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (still) {
      _c.stop();
      _c.value = 0;
      _started = false;
    } else if (!_started) {
      _started = true;
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The layout slot is the old spinner's 36dp; the art paints larger
    // around it, so swapping it in never makes a Column taller.
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).loading,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, -8 * Curves.easeInOut.transform(_c.value)),
          child: child,
        ),
        child: GenieArt(kind: widget.kind, size: 36, artSize: widget.size),
      ),
    );
  }
}

/// Lays a genie over the empty top corner of [child] without touching its
/// layout. Hidden below [minWidth] so narrow screens stay exactly as they
/// were.
class GenieCorner extends StatelessWidget {
  const GenieCorner({
    super.key,
    required this.kind,
    required this.child,
    this.size = 56,
    this.top = 0,
    this.end = 0,
    this.minWidth = 600,
  });

  final GenieKind kind;
  final Widget child;
  final double size;
  final double top;
  final double end;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < minWidth) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        PositionedDirectional(
          top: top,
          end: end,
          child: IgnorePointer(
            child: GenieArt(kind: kind, size: size),
          ),
        ),
      ],
    );
  }
}
