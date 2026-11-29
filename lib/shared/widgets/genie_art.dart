import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Every transparent genie illustration. Two are the original delivery
/// genies; the rest are the scene genies, one per screen or state.
enum GenieKind {
  scooter('assets/egypt/delwaqty_genie_scooter.webp'),
  box('assets/egypt/delwaqty_genie_box.webp'),
  adminDashboard('assets/egypt/genie/admin_dashboard.webp'),
  adminReports('assets/egypt/genie/admin_reports.webp'),
  adminSettings('assets/egypt/genie/admin_settings.webp'),
  adminUsers('assets/egypt/genie/admin_users.webp'),
  captainEarnings('assets/egypt/genie/captain_earnings.webp'),
  captainHub('assets/egypt/genie/captain_hub.webp'),
  captainOffline('assets/egypt/genie/captain_offline.webp'),
  captainOnline('assets/egypt/genie/captain_online.webp'),
  captainVehicles('assets/egypt/genie/captain_vehicles.webp'),
  emptyAddresses('assets/egypt/genie/empty_addresses.webp'),
  emptyCart('assets/egypt/genie/empty_cart.webp'),
  emptyFavorites('assets/egypt/genie/empty_favorites.webp'),
  emptyNotifications('assets/egypt/genie/empty_notifications.webp'),
  emptyWallet('assets/egypt/genie/empty_wallet.webp'),
  error('assets/egypt/genie/error.webp'),
  loaderBox('assets/egypt/genie/loader_box.webp'),
  loaderLamp('assets/egypt/genie/loader_lamp.webp'),
  loaderSpin('assets/egypt/genie/loader_spin.webp'),
  merchantInventory('assets/egypt/genie/merchant_inventory.webp'),
  merchantReviews('assets/egypt/genie/merchant_reviews.webp'),
  merchantStore('assets/egypt/genie/merchant_store.webp'),
  noInternet('assets/egypt/genie/nointernet.webp'),
  orderDelivered('assets/egypt/genie/order_delivered.webp'),
  orderPlaced('assets/egypt/genie/order_placed.webp'),
  trackArrived('assets/egypt/genie/track_arrived.webp'),
  trackDelivered('assets/egypt/genie/track_delivered.webp'),
  trackFound('assets/egypt/genie/track_found.webp'),
  trackOnway('assets/egypt/genie/track_onway.webp'),
  trackSearching('assets/egypt/genie/track_searching.webp'),
  support('assets/egypt/genie/support.webp'),
  rewards('assets/egypt/genie/rewards.webp'),
  suggestions('assets/egypt/genie/suggestions.webp'),
  offers('assets/egypt/genie/offers.webp'),
  bookings('assets/egypt/genie/bookings.webp'),
  gallery('assets/egypt/genie/gallery.webp'),
  complaints('assets/egypt/genie/complaints.webp'),
  banners('assets/egypt/genie/banners.webp'),
  loginRequired('assets/egypt/genie/login_required.webp'),
  auditLog('assets/egypt/genie/audit_log.webp'),
  escalations('assets/egypt/genie/escalations.webp'),
  verifyApproved('assets/egypt/genie/verify_approved.webp'),
  verifyPending('assets/egypt/genie/verify_pending.webp');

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
