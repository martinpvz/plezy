import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../focus/dpad_navigator.dart';
import '../../i18n/strings.g.dart';
import '../sheet.dart';
import '../tokens.dart';
import '../tv/tv_focus.dart';
import '../tv/tv_tokens.dart';
import '../tv/tv_layout.dart';
import 'choice_sheets.dart' show KSheetCapsule, KSheetTitle;

/// Opens the numeric value sheet (mockup Valor.dc.html): centred title and
/// description, a big value between round -/+ buttons, a slider with
/// min/mid/max labels, optional preset chips and a white "Guardar" capsule.
Future<void> showKValueSheet(
  BuildContext context, {
  required String title,
  String? description,
  String suffix = '',
  required int min,
  required int max,
  required int value,
  int step = 1,
  List<int> presets = const [],
  required Future<void> Function(int value) onSave,
}) {
  return showKSheet<void>(
    context,
    isScrollControlled: true,
    builder: (sheetContext) => KValueSheetBody(
      title: title,
      description: description,
      suffix: suffix,
      min: min,
      max: max,
      value: value,
      step: step,
      presets: presets,
      onSave: onSave,
      onClose: () => Navigator.of(sheetContext).maybePop(),
    ),
  );
}

/// Content of [showKValueSheet].
class KValueSheetBody extends StatefulWidget {
  const KValueSheetBody({
    super.key,
    required this.title,
    this.description,
    this.suffix = '',
    required this.min,
    required this.max,
    required this.value,
    this.step = 1,
    this.presets = const [],
    required this.onSave,
    this.onClose,
  });

  final String title;
  final String? description;
  final String suffix;
  final int min;
  final int max;
  final int value;
  final int step;
  final List<int> presets;
  final Future<void> Function(int value) onSave;
  final VoidCallback? onClose;

  @override
  State<KValueSheetBody> createState() => _KValueSheetBodyState();
}

class _KValueSheetBodyState extends State<KValueSheetBody> {
  late int _value = _clamp(widget.value);

  /// TV: the D-pad starts on "+", or on "-" when there is nothing left to add.
  late final bool _opensAtMax = _value >= widget.max;
  bool _editing = false;
  bool _saving = false;
  final TextEditingController _text = TextEditingController();
  final FocusNode _textFocus = FocusNode();

  static const _sliderMaxSteps = 400;

  int get _step => widget.step < 1 ? 1 : widget.step;

  int _clamp(int v) => v.clamp(widget.min, widget.max);

  bool get _hasSlider => widget.max > widget.min && (widget.max - widget.min) / _step <= _sliderMaxSteps;

  String _label(int v) => widget.suffix.isEmpty ? '$v' : '$v ${widget.suffix}';

  void _set(int v) {
    v = _clamp(v);
    if (v == _value) {
      if (_editing) setState(() => _editing = false);
      return;
    }
    HapticFeedback.selectionClick();
    // A chosen value wins over text typed but not confirmed.
    setState(() {
      _value = v;
      _editing = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _textFocus.addListener(_onFocus);
  }

  void _onFocus() {
    if (!_textFocus.hasFocus && _editing && mounted) _commitEdit();
  }

  void _startEdit() {
    _text.text = '$_value';
    _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    setState(() => _editing = true);
    _textFocus.requestFocus();
  }

  void _commitEdit() {
    if (!_editing) return;
    final parsed = int.tryParse(_text.text.trim());
    setState(() {
      if (parsed != null) _value = _clamp(parsed);
      _editing = false;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_editing) _commitEdit();
    _saving = true;
    try {
      await widget.onSave(_value);
    } finally {
      _saving = false;
    }
    if (!mounted) return;
    widget.onClose?.call();
  }

  @override
  void dispose() {
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final desc = widget.description;
    final tv = kinoraTvLayout(context);
    final divisions = _hasSlider ? ((widget.max - widget.min) / _step).ceil() : null;
    return Padding(
      padding: tv
          ? const EdgeInsets.fromLTRB(56, 64, 56, 48)
          : EdgeInsets.fromLTRB(20, 28, 20, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tv)
              KSheetTitle(widget.title, message: desc)
            else
              Text(
                widget.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: KColors.text,
                ),
              ),
            if (!tv && desc != null && desc.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  desc,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.4, color: KColors.textSecondary),
                ),
              ),
            SizedBox(height: tv ? 40 : 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _StepButton(
                  key: const ValueKey('value-sheet-minus'),
                  icon: Icons.remove_rounded,
                  label: t.accessibility.decrease,
                  enabled: _value > widget.min,
                  autofocus: _opensAtMax,
                  onStep: () => _set(_value - _step),
                ),
                Flexible(
                  child: _editing
                      ? SizedBox(
                          width: 160,
                          child: TextField(
                            key: const ValueKey('value-sheet-field'),
                            controller: _text,
                            focusNode: _textFocus,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            style: _bigStyle,
                            decoration: const InputDecoration(border: InputBorder.none, isDense: true),
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            onSubmitted: (_) => _commitEdit(),
                          ),
                        )
                      : GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _startEdit,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _label(_value),
                              key: const ValueKey('value-sheet-value'),
                              style: tv ? _bigStyle.copyWith(fontSize: 96, letterSpacing: -3) : _bigStyle,
                            ),
                          ),
                        ),
                ),
                _StepButton(
                  key: const ValueKey('value-sheet-plus'),
                  icon: Icons.add_rounded,
                  label: t.accessibility.increase,
                  enabled: _value < widget.max,
                  autofocus: !_opensAtMax,
                  onStep: () => _set(_value + _step),
                ),
              ],
            ),
            if (divisions != null) ...[
              const SizedBox(height: 20),
              SliderTheme(
                data: _sliderTheme,
                // TV: it only shows where the value is. Focused it would take all four directions, and the presets
                // and "Guardar" under it could not be reached.
                child: ExcludeFocus(
                  excluding: tv,
                  child: Slider(
                    key: const ValueKey('value-sheet-slider'),
                    min: widget.min.toDouble(),
                    max: widget.max.toDouble(),
                    divisions: divisions,
                    value: _value.toDouble(),
                    onChanged: (v) => _set(widget.min + (((v - widget.min) / _step).round() * _step)),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_label(widget.min), style: tv ? _tvTickStyle : _tickStyle),
                  Text(_label(widget.min + ((widget.max - widget.min) ~/ 2)), style: tv ? _tvTickStyle : _tickStyle),
                  Text(_label(widget.max), style: tv ? _tvTickStyle : _tickStyle),
                ],
              ),
            ],
            if (widget.presets.isNotEmpty) ...[
              const SizedBox(height: 20),
              KPillChips<int>(
                values: [
                  for (final p in widget.presets)
                    if (p >= widget.min && p <= widget.max) p,
                ],
                selected: _value,
                labelOf: _label,
                onSelected: _set,
              ),
            ],
            SizedBox(height: tv ? 36 : 20),
            if (tv)
              KSheetCapsule(key: const ValueKey('value-sheet-save'), label: t.common.save, onTap: _save)
            else
              GestureDetector(
                key: const ValueKey('value-sheet-save'),
                behavior: HitTestBehavior.opaque,
                onTap: _save,
                child: Container(
                  height: 50,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.all(Radius.circular(25)),
                  ),
                  child: Text(
                    t.common.save,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF000000),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static const TextStyle _bigStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: 56,
    fontWeight: FontWeight.w800,
    letterSpacing: -2,
    height: 1.1,
    color: KColors.text,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle _tvTickStyle = TextStyle(
    fontFamily: 'Inter',
    fontSize: KTv.textSmall,
    color: KColors.textTertiary,
  );

  static const TextStyle _tickStyle = TextStyle(fontFamily: 'Inter', fontSize: 12, color: KColors.textTertiary);

  static const SliderThemeData _sliderTheme = kPillSliderTheme;
}

/// The Kinora slider: a 6 px white track and a 28 px round white thumb (the value sheet's and the density row's).
const SliderThemeData kPillSliderTheme = SliderThemeData(
  trackHeight: 6,
  activeTrackColor: Color(0xFFFFFFFF),
  inactiveTrackColor: Color(0x2EFFFFFF),
  thumbColor: Color(0xFFFFFFFF),
  overlayColor: Color(0x00000000),
  overlayShape: RoundSliderOverlayShape(overlayRadius: 0),
  thumbShape: _KThumbShape(),
  trackShape: RoundedRectSliderTrackShape(),
  showValueIndicator: ShowValueIndicator.never,
  activeTickMarkColor: Color(0x00000000),
  inactiveTickMarkColor: Color(0x00000000),
  tickMarkShape: RoundSliderTickMarkShape(tickMarkRadius: 0),
);

class _KThumbShape extends SliderComponentShape {
  const _KThumbShape();

  static final Paint _shadow = Paint()
    ..color = const Color(0x80000000)
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
  static final Paint _fill = Paint()..color = const Color(0xFFFFFFFF);

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size.square(28);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(center.translate(0, 2), 14, _shadow);
    canvas.drawCircle(center, 14, _fill);
  }
}

/// Row of equal pill chips (selected = white fill, black text): presets of the
/// value sheet and the options of a segmented settings row.
class KPillChips<T> extends StatelessWidget {
  const KPillChips({
    super.key,
    required this.values,
    required this.selected,
    this.labelOf,
    this.builder,
    required this.onSelected,
  }) : assert(labelOf != null || builder != null);

  final List<T> values;
  final T? selected;
  final String Function(T)? labelOf;

  /// Custom label (e.g. a segment's widget); inherits the chip's text style.
  final Widget Function(T)? builder;
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) {
    final gap = kinoraTvLayout(context) ? KTv.chipGap : 8.0;
    return Row(
      children: [
        for (var i = 0; i < values.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            child: _Chip(
              label: builder != null ? builder!(values[i]) : Text(labelOf!(values[i])),
              first: i == 0,
              selected: values[i] == selected,
              onTap: onSelected == null ? null : () => onSelected!(values[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.first, required this.selected, this.onTap});
  final Widget label;
  final bool first;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? const Color(0xFF000000) : KColors.text;
    if (kinoraTvLayout(context)) return _TvChip(label: label, first: first, selected: selected, onTap: onTap);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 36,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFFFFFFF) : const Color(0x12FFFFFF),
            borderRadius: const BorderRadius.all(Radius.circular(18)),
            border: Border.all(color: selected ? const Color(0xFFFFFFFF) : KColors.glassBorder),
          ),
          child: DefaultTextStyle.merge(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600, color: fg),
            // Fixed 36 pt chip: shrink the label (scale capped) instead of
            // ellipsizing it away on narrow rows or large text.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: IconTheme.merge(
                  data: IconThemeData(size: 16, color: fg),
                  child: label,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 44 px round -/+ button; holding it repeats.
class _StepButton extends StatefulWidget {
  const _StepButton({
    super.key,
    required this.icon,
    required this.label,
    required this.enabled,
    required this.autofocus,
    required this.onStep,
  });
  final IconData icon;
  final String label;
  final bool enabled;

  /// TV only.
  final bool autofocus;
  final VoidCallback onStep;

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  Timer? _timer;

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _startRepeat() {
    _stop();
    _timer = Timer.periodic(const Duration(milliseconds: 90), (_) => widget.onStep());
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kinoraTvLayout(context)) {
      return _TvStepButton(
        icon: widget.icon,
        label: widget.label,
        enabled: widget.enabled,
        autofocus: widget.autofocus,
        onStep: widget.onStep,
      );
    }
    return Semantics(
      button: true,
      label: widget.label,
      enabled: widget.enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onStep : null,
        onLongPressStart: widget.enabled ? (_) => _startRepeat() : null,
        onLongPressEnd: (_) => _stop(),
        onLongPressCancel: _stop,
        child: Opacity(
          opacity: widget.enabled ? 1 : 0.4,
          child: Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(color: Color(0x1FFFFFFF), shape: BoxShape.circle),
            child: Icon(widget.icon, size: 22, color: KColors.text),
          ),
        ),
      ),
    );
  }
}

/// TV chip: a compact capsule, focusable; focused it is solid white with black text, chosen a translucent white.
class _TvChip extends StatefulWidget {
  const _TvChip({required this.label, required this.first, required this.selected, this.onTap});
  final Widget label;

  /// Left from the first chip is the page's (Settings goes back to its list).
  final bool first;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_TvChip> createState() => _TvChipState();
}

class _TvChipState extends State<_TvChip> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    // Only focus is solid white; the chosen chip is a translucent white fill.
    final fg = _focused ? const Color(0xFF000000) : KColors.text;
    return KTvFocusable(
      ring: false,
      shadow: false,
      // Wide chips side by side: the smaller growth stays inside the gap.
      scale: KTv.wideButtonFocusScale,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(KTv.pillHeight / 2)),
      onSelect: widget.onTap,
      onKeyEvent: (node, event) =>
          !widget.first &&
              event.isActionable &&
              event.logicalKey.isLeftKey &&
              node.focusInDirection(TraversalDirection.left)
          ? KeyEventResult.handled
          : KeyEventResult.ignored,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      child: Container(
        height: KTv.pillHeight,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: _focused ? KTv.focusFill : (widget.selected ? KTv.selectedFill : KTv.glass),
          borderRadius: const BorderRadius.all(Radius.circular(KTv.pillHeight / 2)),
        ),
        child: DefaultTextStyle.merge(
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: 'Inter', fontSize: 24, fontWeight: FontWeight.w700, color: fg),
          child: IconTheme.merge(
            data: IconThemeData(size: 26, color: fg),
            child: widget.label,
          ),
        ),
      ),
    );
  }
}

/// TV -/+ button: 96 px circle, focusable; holding OK repeats at the remote's own rate.
class _TvStepButton extends StatefulWidget {
  const _TvStepButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.autofocus,
    required this.onStep,
  });
  final IconData icon;
  final String label;
  final bool enabled;
  final bool autofocus;
  final VoidCallback onStep;

  @override
  State<_TvStepButton> createState() => _TvStepButtonState();
}

class _TvStepButtonState extends State<_TvStepButton> {
  bool _focused = false;

  /// OK went down on this button: one still held from the row that opened the panel steps nothing.
  bool _held = false;

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (!event.logicalKey.isSelectKey) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) {
      if (_held && widget.enabled) widget.onStep();
      return KeyEventResult.handled;
    }
    _held = event is KeyDownEvent;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final fg = _focused ? const Color(0xFF000000) : KColors.text;
    return KTvFocusable(
      autofocus: widget.autofocus,
      ring: false,
      shadow: false,
      scale: KTv.buttonFocusScale,
      scrollIntoView: false,
      borderRadius: const BorderRadius.all(Radius.circular(48)),
      semanticLabel: widget.label,
      onSelect: widget.enabled ? widget.onStep : null,
      onKeyEvent: _onKey,
      onFocusChange: (f) {
        if (!f) _held = false;
        if (_focused != f) setState(() => _focused = f);
      },
      child: Opacity(
        opacity: widget.enabled ? 1 : 0.4,
        child: Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(color: _focused ? KTv.focusFill : KTv.glass, shape: BoxShape.circle),
          child: Icon(widget.icon, size: 40, color: fg),
        ),
      ),
    );
  }
}
