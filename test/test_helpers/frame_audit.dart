import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What one frame cost the UI thread, counted rather than timed: a widget
/// test's clock says nothing about a phone, but a frame that builds 124
/// images and runs 220 layouts is the same frame there.
class FrameCost {
  FrameCost(this.builds, this.layouts);

  /// Widgets built (first builds and rebuilds), by type.
  final Map<Type, int> builds;

  /// Render objects whose `performLayout` ran, by type name. A render object
  /// asked to lay out with the constraints it already had, and not dirty, is
  /// not counted: it returned at once.
  final Map<String, int> layouts;

  int get buildCount => builds.values.fold(0, (sum, n) => sum + n);
  int get layoutCount => layouts.values.fold(0, (sum, n) => sum + n);
  int built(Type type) => builds[type] ?? 0;
  int laidOut(String type) => layouts[type] ?? 0;

  static String _top(Map<Object, int> counts, int n) {
    final entries = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(n).map((e) => '${e.key}x${e.value}').join(' ');
  }

  @override
  String toString() =>
      '$buildCount builds (${_top(builds, 12)}), '
      '$layoutCount layouts (${_top(layouts, 12)})';
}

/// Counts what the frames pumped inside [body] build and lay out.
///
/// Builds come from [debugOnRebuildDirtyWidget]. Layouts come from
/// [debugPrintLayouts], the one hook that also reports a dirty render object
/// laid out by the pipeline itself (a relayout boundary): the timeline events
/// of [debugProfileLayoutsEnabled] are only sent for the children it visits.
Future<FrameCost> auditFrames(Future<void> Function() body) async {
  final builds = <Type, int>{};
  final layouts = <String, int>{};
  final previousRebuild = debugOnRebuildDirtyWidget;
  final previousPrint = debugPrint;
  debugOnRebuildDirtyWidget = (element, builtOnce) {
    builds.update(element.widget.runtimeType, (n) => n + 1, ifAbsent: () => 1);
  };
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message == null || !message.startsWith('Laying out (')) return;
    final name = message.substring(message.indexOf(')') + 2).split(RegExp(r'[#\s]')).first;
    layouts.update(name, (n) => n + 1, ifAbsent: () => 1);
  };
  debugPrintLayouts = true;
  try {
    await body();
  } finally {
    debugPrintLayouts = false;
    debugPrint = previousPrint;
    debugOnRebuildDirtyWidget = previousRebuild;
  }
  return FrameCost(builds, layouts);
}

/// One frame, [duration] after the last.
Future<FrameCost> auditFrame(WidgetTester tester, [Duration duration = const Duration(microseconds: 8333)]) =>
    auditFrames(() => tester.pump(duration));
