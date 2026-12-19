import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/main.dart' show buildAppTheme;

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('iOS style buttons use Inter in ${brightness.name}', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(brightness),
          home: CupertinoButton(
            onPressed: () {},
            child: const Text('Ödeme bildir'),
          ),
        ),
      );
      final text = tester.widget<RichText>(
        find.descendant(
          of: find.text('Ödeme bildir'),
          matching: find.byType(RichText),
        ),
      );
      expect(text.text.style!.fontFamily, 'Inter');
    });
  }
}
