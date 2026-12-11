import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/tv/detail/tv_detail_parts.dart';

/// The detail lays its badges out in a Wrap (loose constraints the width of
/// the column). A badge must keep its own width there, not grow into a long
/// empty box.
void main() {
  testWidgets('badges keep their own width inside a wide Wrap', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 1000,
            child: Wrap(spacing: 12, children: [KTvSolidBadge('4K'), KTvOutlineBadge('HDR'), KTvOutlineBadge('PG-13')]),
          ),
        ),
      ),
    );

    for (final label in ['4K', 'HDR', 'PG-13']) {
      final badge = find.ancestor(of: find.text(label), matching: find.byType(Container)).first;
      expect(tester.getSize(badge).width, lessThan(200), reason: label);
      expect(tester.getSize(badge).height, 30, reason: label);
    }
    // All three share the first line.
    expect(tester.getTopLeft(find.text('PG-13')).dy, tester.getTopLeft(find.text('4K')).dy);
  });
}
