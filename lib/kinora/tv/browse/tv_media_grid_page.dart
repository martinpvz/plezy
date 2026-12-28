import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_server_client.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../tokens.dart';
import '../home/tv_rows.dart';
import '../tv_baked_art.dart';
import '../tv_button.dart';
import '../tv_focus.dart';
import '../tv_side_panel.dart';
import '../tv_skeletons.dart';
import '../tv_tokens.dart';
import 'tv_browse_kit.dart';
import '../../loader.dart';

const double _kBackdropHeight = 520;

/// Test hook: the artwork of the header backdrop (replaces the server image).
@visibleForTesting
ImageProvider? Function(String path)? kTvGridDebugArtProvider;

/// The dark ramp laid over the header artwork.
const LinearGradient _kBackdropScrim = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0x99000000), Color(0x73000000), KColors.bg],
  stops: [0, 0.55, 1],
);

/// Action pill shown in [KTvMediaGridPage]'s header.
class KTvHeaderAction {
  const KTvHeaderAction({
    required this.icon,
    required this.label,
    required this.onSelect,
    this.destructive = false,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onSelect;
  final bool destructive;
  final bool selected;
}

/// Reusable Kinora TV media-grid page for Collections, Hubs, Playlists, and Actors.
/// Drawn inside a [KTvCanvas] with flat surfaces (no blur) and D-pad navigation
/// between Back -> optional "MÁS" synopsis -> action chips -> 6-column grid.
class KTvMediaGridPage extends StatefulWidget {
  const KTvMediaGridPage({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemAt,
    required this.clientFor,
    required this.onOpenIndex,
    required this.onBack,
    this.subtitle,
    this.facts = const [],
    this.description,
    this.actions = const [],
    this.leadingPosterPath,
    this.leadingAvatarPath,
    this.leadingIsAvatar = false,
    this.leadingLocalFilePath,
    this.leadingClient,
    this.backdropPath,
    this.backdropLocalFilePath,
    this.backdropClient,
    this.localFilePathFor,
    this.square = false,
    this.loading = false,
    this.loadingMore = false,
    this.errorMessage,
    this.emptyMessage,
    this.onRetry,
    this.onItemVisible,
    this.onNearEnd,
    this.loadMoreFailed = false,
    this.onRetryMore,
  });

  final String title;
  final String? subtitle;
  final List<({String label, String value})> facts;
  final String? description;
  final List<KTvHeaderAction> actions;

  final String? leadingPosterPath;
  final String? leadingAvatarPath;
  final bool leadingIsAvatar;
  final String? leadingLocalFilePath;
  final MediaServerClient? leadingClient;

  final String? backdropPath;
  final String? backdropLocalFilePath;
  final MediaServerClient? backdropClient;

  final int itemCount;
  final MediaItem? Function(int index) itemAt;
  final MediaServerClient? Function(MediaItem item) clientFor;
  final String? Function(MediaItem item)? localFilePathFor;
  final void Function(int index, MediaItem item) onOpenIndex;
  final VoidCallback onBack;

  final bool square;
  final bool loading;
  final bool loadingMore;
  final String? errorMessage;
  final String? emptyMessage;
  final VoidCallback? onRetry;
  final void Function(int index)? onItemVisible;
  final VoidCallback? onNearEnd;

  /// A later page failed: the grid stops there, so under it the message and a
  /// focusable Reintentar ([onRetryMore]) say so.
  final bool loadMoreFailed;
  final VoidCallback? onRetryMore;

  @override
  State<KTvMediaGridPage> createState() => KTvMediaGridPageState();
}

class KTvMediaGridPageState extends State<KTvMediaGridPage> {
  final GlobalKey<KTvFocusGridState> _gridKey = GlobalKey<KTvFocusGridState>();
  final FocusNode _backNode = FocusNode(debugLabel: 'ktv-gridpage-back');
  final FocusNode _moreNode = FocusNode(debugLabel: 'ktv-gridpage-more');
  final FocusNode _retryNode = FocusNode(debugLabel: 'ktv-gridpage-retry');
  final FocusNode _footerRetryNode = FocusNode(debugLabel: 'ktv-gridpage-footer-retry');
  final List<FocusNode> _chipNodes = [];
  bool _initialFocused = false;

  FocusNode _chipNode(int i) {
    while (_chipNodes.length <= i) {
      _chipNodes.add(FocusNode(debugLabel: 'ktv-gridpage-chip-${_chipNodes.length}'));
    }
    return _chipNodes[i];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tryInitialFocus();
    });
  }

  @override
  void didUpdateWidget(KTvMediaGridPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemCount == 0 && widget.itemCount > 0 && !_initialFocused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tryInitialFocus();
      });
    } else if (oldWidget.errorMessage != widget.errorMessage && widget.errorMessage != null && !_initialFocused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tryInitialFocus();
      });
    }
  }

  @override
  void dispose() {
    _backNode.dispose();
    _moreNode.dispose();
    _retryNode.dispose();
    _footerRetryNode.dispose();
    for (final node in _chipNodes) {
      node.dispose();
    }
    super.dispose();
  }

  bool get _hasDescription => widget.description != null && widget.description!.trim().isNotEmpty;

  void _tryInitialFocus() {
    if (_initialFocused) return;
    if (widget.itemCount > 0 && (_gridKey.currentState?.focusInitial() ?? false)) {
      _initialFocused = true;
      return;
    }
    if (widget.errorMessage != null && widget.itemCount == 0 && _retryNode.context != null) {
      _retryNode.requestFocus();
      _initialFocused = true;
      return;
    }
    if (widget.actions.isNotEmpty && _chipNode(0).context != null) {
      _chipNode(0).requestFocus();
      return;
    }
    if (_backNode.context != null) {
      _backNode.requestFocus();
    }
  }

  void _focusHeaderBottom() {
    if (widget.actions.isNotEmpty && _chipNode(0).context != null) {
      _chipNode(0).requestFocus();
    } else if (_hasDescription && _moreNode.context != null) {
      _moreNode.requestFocus();
    } else {
      _backNode.requestFocus();
    }
  }

  void _focusFromBackDown() {
    if (_hasDescription && _moreNode.context != null) {
      _moreNode.requestFocus();
    } else if (widget.actions.isNotEmpty && _chipNode(0).context != null) {
      _chipNode(0).requestFocus();
    } else if (widget.itemCount > 0) {
      _gridKey.currentState?.focusInitial();
    } else if (widget.errorMessage != null && _retryNode.context != null) {
      _retryNode.requestFocus();
    }
  }

  void _focusFromChipsDown() {
    if (widget.itemCount > 0) {
      _gridKey.currentState?.focusInitial();
    } else if (widget.errorMessage != null && _retryNode.context != null) {
      _retryNode.requestFocus();
    }
  }

  void _openDescriptionPanel() {
    final text = widget.description;
    if (text == null || text.trim().isEmpty) return;
    unawaited(
      showKTvSidePanel<void>(
        context,
        builder: (panelContext) => KTvPanelScaffold(
          title: widget.title,
          subtitle: widget.subtitle,
          body: Text(
            text,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 26, height: 1.5, color: Color(0xEBFFFFFF)),
          ),
          footer: KTvPanelButton(
            label: t.common.close,
            autofocus: true,
            onSelect: () => Navigator.of(panelContext).maybePop(),
          ),
        ),
      ),
    );
  }

  KeyEventResult _backKey(FocusNode node, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _focusFromBackDown();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (widget.actions.isNotEmpty && _chipNode(0).context != null) {
        _chipNode(0).requestFocus();
      } else if (_hasDescription && _moreNode.context != null) {
        _moreNode.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _moreKey(FocusNode node, KeyEvent event) {
    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      _backNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (widget.actions.isNotEmpty && _chipNode(0).context != null) {
        _chipNode(0).requestFocus();
      } else if (widget.itemCount > 0) {
        _gridKey.currentState?.focusInitial();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildHeaderLeading() {
    if (widget.leadingIsAvatar ||
        widget.leadingAvatarPath != null ||
        (widget.leadingPosterPath == null && widget.facts.isNotEmpty)) {
      const size = 128.0;
      return ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: OptimizedMediaImage(
            client: widget.leadingClient,
            imagePath: widget.leadingAvatarPath,
            localFilePath: widget.leadingLocalFilePath,
            width: size,
            height: size,
            imageType: ImageType.avatar,
            fallbackIcon: Symbols.person_rounded,
          ),
        ),
      );
    }
    if (widget.leadingPosterPath != null || widget.leadingLocalFilePath != null) {
      const w = 132.0;
      final h = widget.square ? w : w * 1.5;
      return ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(KTv.posterRadius)),
        child: SizedBox(
          width: w,
          height: h,
          child: OptimizedMediaImage(
            client: widget.leadingClient,
            imagePath: widget.leadingPosterPath,
            localFilePath: widget.leadingLocalFilePath,
            width: w,
            height: h,
            imageType: widget.square ? ImageType.square : ImageType.poster,
            fallbackIcon: Symbols.collections_bookmark_rounded,
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  bool get _hasSubtitle => widget.subtitle != null && widget.subtitle!.isNotEmpty;

  bool get _hasLeading =>
      widget.leadingIsAvatar ||
      widget.leadingAvatarPath != null ||
      widget.leadingPosterPath != null ||
      widget.leadingLocalFilePath != null ||
      widget.facts.isNotEmpty;

  /// Only a name over the cards: they move up, so no empty band is left where the chips would be.
  bool get _titleOnly =>
      widget.actions.isEmpty &&
      !_hasSubtitle &&
      !_hasLeading &&
      !_hasDescription &&
      (widget.itemCount > 0 || (widget.loading && widget.errorMessage == null));

  static const double _titleOnlyHeight = 246;

  Widget _buildHeader(BuildContext context) {
    final chips = [
      for (final action in widget.actions)
        KTvChipSpec(icon: action.icon, label: action.label, selected: action.selected, onSelect: action.onSelect),
    ];
    final factStyle = KText.callout.copyWith(fontSize: KTv.textSmall, color: KColors.textSecondary);

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        KTvPageTitle(widget.title),
        if (_hasSubtitle) ...[
          const SizedBox(height: 6),
          Text(
            widget.subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KText.callout.copyWith(fontSize: KTv.textBody, color: KColors.textSecondary),
          ),
        ],
        if (widget.facts.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 32,
            runSpacing: 4,
            children: [
              for (final fact in widget.facts.take(3))
                Text.rich(
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${fact.label}: ',
                        style: factStyle.copyWith(color: KColors.textTertiary),
                      ),
                      TextSpan(text: fact.value, style: factStyle),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (_hasDescription) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Text(
                    widget.description!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: factStyle.copyWith(height: 1.35),
                  ),
                ),
              ),
              const SizedBox(width: KTv.buttonGap),
              KTvButton(
                label: t.kinoraDetail.more,
                size: KTvButtonSize.compact,
                focusNode: _moreNode,
                onSelect: _openDescriptionPanel,
                onKeyEvent: _moreKey,
              ),
            ],
          ),
        ],
        if (chips.isNotEmpty) ...[
          const SizedBox(height: 22),
          KTvChipRow(
            chips: chips,
            nodes: [for (var i = 0; i < chips.length; i++) _chipNode(i)],
            onUp: () {
              if (_hasDescription && _moreNode.context != null) {
                _moreNode.requestFocus();
              } else {
                _backNode.requestFocus();
              }
            },
            onDown: _focusFromChipsDown,
          ),
        ],
      ],
    );

    // The way back sits above the name, so the name keeps the place it has on every page.
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: _titleOnly ? _titleOnlyHeight : kTvPageHeaderHeight),
      child: Stack(
        children: [
          Positioned(
            left: KTv.padH,
            top: KTv.barTop,
            child: _BackButton(node: _backNode, onSelect: widget.onBack, onKeyEvent: _backKey),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(KTv.padH, kTvPageTitleTop, KTv.padH, _titleOnly ? 0 : 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: text),
                if (_hasLeading) ...[const SizedBox(width: 32), _buildHeaderLeading()],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(String text, {bool retry = false}) => KTvPageMessage(
    text,
    retryNode: _retryNode,
    onRetry: retry && widget.onRetry != null
        ? () {
            // The button gives way to the loading skeleton: let the page place
            // focus again once content (or the error) returns.
            _initialFocused = false;
            widget.onRetry?.call();
          }
        : null,
    onRetryKey: (_, event) {
      if (event.isActionable && event.logicalKey == LogicalKeyboardKey.arrowUp) {
        _focusHeaderBottom();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
  );

  Widget _body(BuildContext context) {
    if (widget.errorMessage != null && widget.itemCount == 0) {
      return _message(widget.errorMessage!, retry: widget.onRetry != null);
    }
    if (widget.loading && widget.itemCount == 0) {
      return KTvGridSkeleton(square: widget.square);
    }
    if (widget.itemCount == 0) {
      return _message(widget.emptyMessage ?? t.discover.noContentAvailable);
    }

    const columns = KTv.gridColumns;
    const gap = KTv.cardGap;
    const cellW = (KTv.designWidth - 2 * KTv.padH - (columns - 1) * gap) / columns;
    final artH = widget.square ? cellW : cellW * 1.5;

    return KTvFocusGrid(
      key: _gridKey,
      itemCount: widget.itemCount,
      columns: columns,
      cellHeight: artH + KTv.captionHeight,
      crossSpacing: gap,
      mainSpacing: 36,
      onTopBoundary: _focusHeaderBottom,
      onNearEnd: widget.onNearEnd,
      footerNode: _footerRetryNode,
      footer: widget.loadMoreFailed && widget.onRetryMore != null
          ? KTvRetryFooter(
              node: _footerRetryNode,
              message: t.errors.unableToLoad(context: widget.title),
              onRetry: widget.onRetryMore!,
              onUp: () => _gridKey.currentState?.focusInitial(),
            )
          : widget.loadingMore
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: KLoader(size: 32)),
            )
          : null,
      itemBuilder: (context, index, node) {
        final item = widget.itemAt(index);
        if (item == null) {
          if (widget.onItemVisible != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) widget.onItemVisible!(index);
            });
          }
          return Align(
            alignment: Alignment.topLeft,
            child: KTvFocusable(
              focusNode: node,
              scrollIntoView: false,
              borderRadius: const BorderRadius.all(Radius.circular(KTv.posterRadius)),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: Color(0x14FFFFFF),
                  borderRadius: BorderRadius.all(Radius.circular(KTv.posterRadius)),
                ),
                child: SizedBox(width: cellW, height: artH),
              ),
            ),
          );
        }
        return Align(
          alignment: Alignment.topLeft,
          child: KTvMediaCard(
            key: ValueKey('${item.globalKey}#$index'),
            item: item,
            client: widget.clientFor(item),
            localFilePath: widget.localFilePathFor?.call(item),
            focusNode: node,
            width: cellW,
            height: artH,
            square: widget.square,
            label: true,
            onSelect: () => widget.onOpenIndex(index, item),
          ),
        );
      },
    );
  }

  KTvArtSource? _debugSource() {
    final path = widget.backdropPath;
    final hook = kTvGridDebugArtProvider;
    final provider = hook == null || path == null ? null : hook(path);
    return provider == null ? null : KTvArtSource(provider: provider);
  }

  @override
  Widget build(BuildContext context) {
    final hasBackdrop = widget.backdropPath != null || widget.backdropLocalFilePath != null;
    return ColoredBox(
      color: KColors.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasBackdrop)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: _kBackdropHeight,
              child: IgnorePointer(
                // Artwork and scrim in one bitmap, one draw: the live pair is
                // two full-width passes on every focus move (the gradient is
                // shaded again each frame).
                child: RepaintBoundary(
                  child: KTvBakedArt(
                    size: const Size(KTv.designWidth, _kBackdropHeight),
                    scrims: const [KTvScrim(_kBackdropScrim)],
                    source: _debugSource(),
                    art: OptimizedMediaImage(
                      client: widget.backdropClient,
                      imagePath: widget.backdropPath,
                      localFilePath: widget.backdropLocalFilePath,
                      width: KTv.designWidth,
                      height: _kBackdropHeight,
                      imageType: ImageType.art,
                      placeholder: (_, _) => const ColoredBox(color: KColors.bg),
                      errorWidget: (_, _, _) => const ColoredBox(color: KColors.bg),
                    ),
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(context),
              Expanded(child: _body(context)),
            ],
          ),
        ],
      ),
    );
  }
}

/// The round way back of a grid page: grey glass, solid white under the D-pad.
class _BackButton extends StatefulWidget {
  const _BackButton({required this.node, required this.onSelect, required this.onKeyEvent});

  final FocusNode node;
  final VoidCallback onSelect;
  final FocusOnKeyEventCallback onKeyEvent;

  @override
  State<_BackButton> createState() => _BackButtonState();
}

class _BackButtonState extends State<_BackButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return KTvFocusable(
      focusNode: widget.node,
      ring: false,
      shadow: false,
      scale: 1.1,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(KTv.buttonHeight / 2)),
      semanticLabel: MaterialLocalizations.of(context).backButtonTooltip,
      onSelect: widget.onSelect,
      onKeyEvent: widget.onKeyEvent,
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: DecoratedBox(
        decoration: BoxDecoration(color: _focused ? KTv.focusFill : KTv.glass, shape: BoxShape.circle),
        child: SizedBox.square(
          dimension: KTv.buttonHeight,
          child: Center(
            child: AppIcon(
              Symbols.arrow_back_ios_new_rounded,
              size: 28,
              weight: 600,
              color: _focused ? KTv.onFocus : KColors.text,
            ),
          ),
        ),
      ),
    );
  }
}
