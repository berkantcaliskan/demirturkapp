// Draws the App Store screenshots from the real screens with the sample
// customer. Skipped unless asked for:
//   $env:STORE_SCREENSHOTS='<output folder>'; flutter test test/store_screenshots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/main.dart';
import 'package:senet_takip/widgets/app_text_size.dart';
import 'package:senet_takip/widgets/website_blurred_background.dart';

import 'fixtures/mehmet_customer.dart';

const _pages = ['Başlangıç', 'Ödemelerim', 'İletişim', 'Evim'];
const _shots = [
  ('light-01-baslangic', 0, 0.0),
  ('light-02-odemelerim', 1, 0.0),
  ('light-03-iletisim', 2, 0.0),
  ('light-04-evim', 3, 0.0),
  ('light-05-harika', 0, 470.0),
  ('light-06-taksitler', 1, 230.0),
  ('dark-01-baslangic', 0, 0.0),
  ('dark-02-odemelerim', 1, 0.0),
  ('dark-03-iletisim', 2, 0.0),
  ('dark-04-evim', 3, 0.0),
];

void main() {
  final output = Platform.environment['STORE_SCREENSHOTS'] ?? '';

  setUpAll(() async {
    Future<void> font(String family, String asset) =>
        (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    for (final family in ['Inter', '.SF Pro Text', '.SF Pro Display']) {
      await font(family, 'assets/fonts/Inter-Variable.ttf');
    }
    await font(
      'packages/cupertino_icons/CupertinoIcons',
      'packages/cupertino_icons/assets/CupertinoIcons.ttf',
    );
    await font('MaterialIcons', 'fonts/MaterialIcons-Regular.otf');
  });

  for (final (device, size, ratio) in [
    ('phone', const Size(440, 956), 3.0), // 6.9": 1320 x 2868
    ('phone-medium', const Size(402, 874), 3.0), // 6.3": 1206 x 2622
    ('tablet', const Size(1032, 1376), 2.0), // 13": 2064 x 2752
  ]) {
    for (final (name, tab, scroll) in _shots) {
      testWidgets('$device-$name', skip: output.isEmpty, (tester) async {
        final tablet = device == 'tablet';
        final brightness = name.startsWith('dark')
            ? Brightness.dark
            : Brightness.light;
        final dark = brightness == Brightness.dark;
        debugDisableShadows = false;
        tester.view
          ..physicalSize = size * ratio
          ..devicePixelRatio = ratio;
        addTearDown(tester.view.reset);
        final state = demoFixture();
        addTearDown(state.dispose);
        final padding = EdgeInsets.only(
          top: tablet ? 24 : 62,
          bottom: tablet ? 20 : 34,
        );
        Widget shell = AppTextScale(
          size: AppTextSize.medium,
          child: WebsiteBlurredBackground(
            child: MainShell(
              appState: state,
              onLogout: () async {},
              connectBackend: false,
              initialCustomerTabIndex: tab,
            ),
          ),
        );
        if (tablet) {
          // Same frame as DemirturkApp draws on wide screens.
          final phone = shell;
          shell = Center(
            child: Container(
              width: 440,
              height: 1200,
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF141312) : const Color(0xFFF8F9FB),
                borderRadius: BorderRadius.circular(38),
                border: Border.all(
                  color: dark
                      ? const Color(0xFFFFF8F0).withValues(alpha: .09)
                      : const Color(0xFF0F172A).withValues(alpha: .06),
                  width: .8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? .50 : .06),
                    blurRadius: 32,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(size: const Size(440, 1200)),
                  child: phone,
                ),
              ),
            ),
          );
        }
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildAppTheme(brightness),
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                devicePixelRatio: ratio,
                padding: padding,
                viewPadding: padding,
                platformBrightness: brightness,
              ),
              child: ColoredBox(
                color: dark ? const Color(0xFF0E0D0C) : const Color(0xFFF1F4F9),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    shell,
                    _StatusBar(tablet: tablet, dark: dark),
                  ],
                ),
              ),
            ),
          ),
        );
        // Photos are decoded outside the fake clock.
        await tester.runAsync(() async {
          for (final element in find.byType(Image).evaluate().toList()) {
            final image = (element.widget as Image).image;
            // Network photos answer 400 in tests; their placeholder is drawn.
            if (image is! NetworkImage) await precacheImage(image, element);
          }
        });
        await tester.pump(const Duration(seconds: 1));
        if (scroll > 0) {
          await tester.drag(find.byType(ListView).first, Offset(0, -scroll));
          await tester.pump(const Duration(seconds: 1));
        }
        expect(tester.takeException(), isNull);
        expect(find.text(_pages[tab]), findsWidgets);
        await tester.runAsync(() async {
          final view = tester.binding.renderViews.single;
          final image = await (view.debugLayer! as OffsetLayer).toImage(
            Offset.zero & (size * ratio),
          );
          expect(image.width, size.width * ratio);
          expect(image.height, size.height * ratio);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('$output/$device-$name.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
        debugDisableShadows = true;
      });
    }
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.tablet, required this.dark});
  final bool tablet;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final color = dark ? Colors.white : Colors.black;
    return IgnorePointer(
      child: Stack(
        children: [
          if (!tablet)
            Positioned(
              top: 11,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  width: 126,
                  height: 37,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(19),
                  ),
                ),
              ),
            ),
          Positioned(
            top: tablet ? 5 : 19,
            left: tablet ? 24 : 36,
            child: Text(
              '9:41',
              style: TextStyle(
                inherit: false,
                fontFamily: 'Inter',
                fontSize: tablet ? 14 : 17,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
          Positioned(
            top: tablet ? 2 : 17,
            right: tablet ? 24 : 30,
            child: Row(
              children: [
                Icon(Icons.signal_cellular_alt, size: 18, color: color),
                const SizedBox(width: 4),
                Icon(CupertinoIcons.wifi, size: 18, color: color),
                const SizedBox(width: 5),
                Icon(CupertinoIcons.battery_full, size: 25, color: color),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: tablet ? 240 : 134,
              height: 5,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
