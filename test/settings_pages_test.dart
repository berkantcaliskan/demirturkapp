import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/screens/customer/customer_account_settings.dart';
import 'package:senet_takip/widgets/app_text_size.dart';
import 'package:senet_takip/widgets/pill_shape.dart';
import 'package:senet_takip/widgets/website_blurred_background.dart';

import 'fixtures/mehmet_customer.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  setUpAll(() async {
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf')))
        .load();
  });

  for (final brightness in Brightness.values) {
    for (final size in AppTextSize.values) {
      testWidgets('Account page at ${brightness.name} ${size.name}', (
        tester,
      ) async {
        // Tall enough to build every row of the list at once.
        await tester.binding.setSurfaceSize(const Size(320, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final state = demoFixture();
        addTearDown(state.dispose);
        var loggedOut = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: withQuietTouch(
              ThemeData(brightness: brightness, fontFamily: 'Inter'),
            ),
            builder: (context, child) =>
                AppTextScale(size: size, child: child!),
            home: Scaffold(
              body: CustomerAccountSettings(
                state: state,
                repository: null,
                onLogout: () => loggedOut = true,
                onUpdated: () async {},
                onThemeChanged: (_) async {},
                onTextSizeChanged: (_) async {},
                onNotifications: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        double top(String text) => tester.getTopLeft(find.text(text)).dy;
        final order = [
          'Profil, şifre ve güvenlik',
          'Görünüm',
          'Yazı boyutu',
          'Bildirimler',
          'Sözleşmelerim',
          'İletişim',
          'Hakkında',
          'Çıkış yap',
          'Gizlilik Politikası',
        ].map(top).toList();
        expect(order, [...order]..sort());
        expect(find.text('Hesabımı sil'), findsNothing);
        expect(find.text('Şifreyi değiştir'), findsNothing);

        // Every company link is visible at once, in two rows of four, under a
        // left-aligned title.
        for (final row in [
          ['Web sitesi', 'Instagram', 'YouTube', 'TikTok'],
          ['E-posta', 'Hepsiemlak', 'Sahibinden', 'Sahibinden 2'],
        ]) {
          final centers = [
            for (final label in row) tester.getCenter(find.text(label)),
          ];
          final x = [for (final center in centers) center.dx];
          expect(x, [...x]..sort());
          for (final center in centers) {
            expect(center.dy, closeTo(centers.first.dy, .5));
          }
        }
        expect(find.text('Sahibinden 1'), findsNothing);
        expect(find.text('Daha fazlasını gör'), findsNothing);
        expect(
          tester.getTopLeft(find.text('Demirtürk bağlantıları')).dx,
          lessThan(50),
        );
        expect(tester.takeException(), isNull);

        // Logout is plain red text: no card around it, no fill behind it.
        final label = find.text('Çıkış yap');
        expect(
          find.ancestor(of: label, matching: find.byType(GlassCard)),
          findsNothing,
        );
        final logout = tester.widget<TextButton>(
          find.ancestor(of: label, matching: find.bySubtype<TextButton>()),
        );
        expect(logout.style!.backgroundColor?.resolve({}), isNull);
        final red = logout.style!.foregroundColor!.resolve({})!;
        final surface = brightness == Brightness.dark
            ? const Color(0xFF141312)
            : const Color(0xFFF8F9FB);
        expect(red.r, greaterThan(red.g));
        expect(_contrast(red, surface), greaterThan(4.5));
        await tester.tap(find.text('Çıkış yap'));
        expect(loggedOut, isTrue);

        // Both settings entries open full pages with a way back.
        await tester.tap(find.text('Hakkında'));
        await tester.pumpAndSettle();
        expect(find.text('Bu sürümdeki yenilikler'), findsOneWidget);
        expect(find.text('Geçmiş sürümler'), findsNothing);
        await tester.tap(find.bySemanticsLabel('Geri'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Profil, şifre ve güvenlik'));
        await tester.pumpAndSettle();
        expect(find.text('Hesap ayarları için oturum açın.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
