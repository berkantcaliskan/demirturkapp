import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/widgets/app_select.dart';
import 'package:senet_takip/widgets/app_text_size.dart';
import 'package:senet_takip/widgets/company_links.dart';
import 'package:senet_takip/widgets/pill_shape.dart';
import 'package:senet_takip/widgets/website_blurred_background.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf')))
        .load();
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
  });

  test('Corners are 75% of a full pill and capped on tall boxes', () {
    bool inside(Rect rect, Offset point) =>
        const Pill75Border().getOuterPath(rect).contains(point);
    const row = Rect.fromLTWH(0, 0, 300, 56);
    // Radius 21: the corner is cut, the edge is straight from 21 px on.
    expect(inside(row, const Offset(2, 2)), isFalse);
    expect(inside(row, const Offset(22, .5)), isTrue);
    expect(inside(row, const Offset(.5, 22)), isTrue);
    const tall = Rect.fromLTWH(0, 0, 300, 400);
    expect(inside(tall, const Offset(.5, 29)), isTrue);
  });

  test('Touch feedback has no spreading ripple', () {
    for (final brightness in Brightness.values) {
      final theme = withQuietTouch(ThemeData(brightness: brightness));
      expect(theme.splashFactory, NoSplash.splashFactory);
      expect(theme.splashColor, Colors.transparent);
      expect(theme.highlightColor, theme.hoverColor);
      expect(theme.listTileTheme.shape, isA<Pill75Border>());
    }
  });

  for (final brightness in Brightness.values) {
    for (final size in AppTextSize.values) {
      testWidgets('Settings controls at ${brightness.name} ${size.name}', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(360, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final key = GlobalKey();
        final name = TextEditingController(text: 'Mehmet Yılmaz');
        final email = TextEditingController(text: 'mehmet@example.invalid');
        final phone = TextEditingController(text: '0 555 555 55 55');
        addTearDown(name.dispose);
        addTearDown(email.dispose);
        addTearDown(phone.dispose);
        var mode = ThemeMode.system;

        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: withQuietTouch(
                ThemeData(
                  brightness: brightness,
                  fontFamily: 'Inter',
                  scaffoldBackgroundColor: brightness == Brightness.dark
                      ? const Color(0xFF141312)
                      : const Color(0xFFF1F4F9),
                ),
              ),
              builder: (context, child) =>
                  AppTextScale(size: size, child: child!),
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) => ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      PillField(controller: name, label: 'Adı ve Soyadı'),
                      const SizedBox(height: 10),
                      PillField(
                        controller: email,
                        label: 'E-posta',
                        readOnly: true,
                        help:
                            'E-posta adresi kaydedildikten sonra değiştirilemez.',
                      ),
                      const SizedBox(height: 10),
                      PillField(controller: phone, label: 'Telefon numarası'),
                      const SizedBox(height: 16),
                      GlassCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            ThemeModeSetting(
                              value: mode,
                              onChanged: (value) =>
                                  setState(() => mode = value),
                            ),
                            TextSizeSetting(value: size, onChanged: (_) {}),
                            ListTile(
                              leading: const Icon(Icons.password),
                              title: const Text('Şifreyi değiştir'),
                              onTap: () {},
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const CompanyContactCard(),
                      const SizedBox(height: 12),
                      const CompanyLinksCard(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> capture(String part) async {
          if (Platform.environment['CAPTURE_ABOUT'] != '1' ||
              size != AppTextSize.medium) {
            return;
          }
          await tester.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final file = File(
              'build/preview/ayarlar-$part-${brightness.name}.png',
            );
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.widget<Text>(find.text('0 (531) 373 00 54')).style!.fontWeight,
          FontWeight.w700,
        );
        await capture('sayfa');

        await tester.tap(find.text('Görünüm'));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check), findsOneWidget);
        await capture('menu');
        await tester.tap(find.text('Koyu'));
        await tester.pumpAndSettle();
        expect(mode, ThemeMode.dark);
        expect(find.byIcon(Icons.check), findsNothing);

        // Tapping outside closes the menu without a change.
        await tester.tap(find.text('Görünüm'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check), findsNothing);
        expect(mode, ThemeMode.dark);

        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Şifreyi değiştir')),
        );
        // The first frame starts the highlight, the second finishes it.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 400));
        await capture('dokunma');
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
