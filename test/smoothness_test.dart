import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/main.dart';
import 'package:senet_takip/widgets/website_blurred_background.dart';

import 'fixtures/mehmet_customer.dart';

void main() {
  setUpAll(
    () => (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'))).load(),
  );

  Future<void> show(WidgetTester tester, {int tab = 0}) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final state = demoFixture();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.dark),
        home: WebsiteBlurredBackground(
          child: MainShell(
            appState: state,
            onLogout: () async {},
            connectBackend: false,
            initialCustomerTabIndex: tab,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('Only the bottom bar blurs what is behind it', (tester) async {
    for (final tab in [0, 1, 2, 3, 4]) {
      await show(tester, tab: tab);
      expect(find.byType(BackdropFilter), findsOneWidget, reason: 'tab $tab');
      expect(find.byType(ImageFiltered), findsNothing, reason: 'tab $tab');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Icon and label are centred in the selected tab', (tester) async {
    for (final scale in [1.0, 1.5]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester);
      final box = tester.getRect(find.byKey(const ValueKey('nav-indicator')));
      final bar = tester.getRect(find.byType(BackdropFilter));
      final icon = tester.getRect(find.byIcon(CupertinoIcons.house_fill));
      final label = tester.getRect(find.text('Başlangıç').last);
      expect(icon.top - box.top, closeTo(box.bottom - label.bottom, 1));
      expect(icon.top, greaterThan(box.top));
      expect(box.top - bar.top, closeTo(bar.bottom - box.bottom, 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('An idle page does not ask for a new frame every time', (
    tester,
  ) async {
    await show(tester, tab: 1);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('Payment information opens the company IBAN', (tester) async {
    await show(tester, tab: 1);
    await tester.tap(find.text('Ödeme bilgileri'));
    await tester.pumpAndSettle();
    expect(find.text('Şirket Banka & IBAN Bilgileri'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
