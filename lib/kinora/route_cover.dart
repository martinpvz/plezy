import 'package:flutter/widgets.dart';

/// Tells a screen whether a page is on top of its route: from the moment one
/// is pushed until its way out has completely finished (the last frame of
/// the exit animation, not the moment the pop starts).
///
/// A screen that swaps what it shows while it is covered, or while the page
/// above is still shrinking back into one of its cards, pulls the floor from
/// under that page: the card it flies back to has moved, and the picture of
/// the screen the page is drawn over (a texture, see `KDetailRoute`) shows
/// rows that no longer exist. Such a screen keeps what it shows while
/// [covered] and applies what arrived meanwhile when it is told the cover is
/// gone.
///
/// Dialogs, menus and sheets do not count: they do not transition the page
/// below, and leave it visible and usable.
class KRouteCover extends ChangeNotifier {
  Animation<double>? _animation;
  bool _covered = false;
  bool _moving = false;

  /// A page route is above the attached route, or still animating away.
  bool get covered => _covered;

  /// The page above is on its way in or out right now: frames in which the
  /// screen below should start nothing of its own.
  bool get moving => _moving;

  /// Follows [route] (call from `didChangeDependencies` with
  /// `ModalRoute.of(context)`). Null detaches.
  void attach(ModalRoute<dynamic>? route) {
    final animation = route?.secondaryAnimation;
    if (identical(animation, _animation)) return;
    _animation?.removeStatusListener(_handleStatus);
    _animation = animation;
    animation?.addStatusListener(_handleStatus);
    _sync();
  }

  void _handleStatus(AnimationStatus status) => _sync();

  void _sync() {
    final animation = _animation;
    final covered = animation != null && !animation.isDismissed;
    final moving = animation != null && animation.isAnimating;
    if (covered == _covered && moving == _moving) return;
    _covered = covered;
    _moving = moving;
    notifyListeners();
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_handleStatus);
    _animation = null;
    super.dispose();
  }
}
