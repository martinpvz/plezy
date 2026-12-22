import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/widgets/bottom_sheet_page_scaffold.dart';

void main() {
  // A sheet that scrolls under the home indicator leaves the inset to its lists: the last row must end above it.
  for (final (inset, expected) in [(0.0, 8.0), (34.0, 42.0)]) {
    testWidgets('a sheet list ends $expected px above the bottom with an inset of $inset', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(padding: EdgeInsets.only(bottom: inset)),
            child: const Align(
              alignment: Alignment.bottomCenter,
              child: Material(
                child: BottomSheetList(
                  children: [
                    SizedBox(height: 48, child: Text('Folders')),
                    SizedBox(height: 48, key: ValueKey('last'), child: Text('Shows')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final list = tester.getRect(find.byType(ListView));
      expect(list.bottom - tester.getRect(find.byKey(const ValueKey('last'))).bottom, expected);
      expect(list.height, 48 * 2 + 8 + expected);
    });
  }
}
