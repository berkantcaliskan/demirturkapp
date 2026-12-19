import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/widgets/company_links.dart';
import 'package:senet_takip/widgets/pill_shape.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Launcher extends UrlLauncherPlatform {
  final opened = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

void main() {
  const maps = {
    TargetPlatform.iOS: {
      'Apple Haritalar': 'https://maps.apple.com/',
      'Google Haritalar': 'https://www.google.com/maps/',
      'Yandex Haritalar': 'https://yandex.com/maps/',
    },
    TargetPlatform.android: {
      'Google Haritalar': 'https://www.google.com/maps/',
      'Yandex Haritalar': 'https://yandex.com/maps/',
      'Diğer harita uygulamaları': 'geo:0,0?q=',
    },
  };
  for (final MapEntry(key: platform, value: choices) in maps.entries) {
    testWidgets('Office address asks for the map app on ${platform.name}', (
      tester,
    ) async {
      final previous = UrlLauncherPlatform.instance;
      final launcher = _Launcher();
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = previous);
      await tester.pumpWidget(
        MaterialApp(
          theme: withQuietTouch(ThemeData()),
          home: const Scaffold(body: CompanyContactCard()),
        ),
      );

      final address = find.text(companyOffice.label);
      await tester.tap(address);
      await tester.pumpAndSettle();
      for (final label in [
        'Apple Haritalar',
        'Google Haritalar',
        'Yandex Haritalar',
        'Diğer harita uygulamaları',
      ]) {
        expect(
          find.text(label),
          choices.containsKey(label) ? findsOneWidget : findsNothing,
        );
      }

      // Nothing opens before a choice, or when the menu is dismissed.
      await tester.tapAt(const Offset(780, 580));
      await tester.pumpAndSettle();
      expect(launcher.opened, isEmpty);

      for (final MapEntry(key: label, value: url) in choices.entries) {
        await tester.tap(address);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(launcher.opened.last, startsWith(url));
        expect(
          Uri.decodeFull(launcher.opened.last),
          contains('Doğu Karadeniz Caddesi Ata Sahil Sitesi No 1 Karasu'),
        );
      }
      expect(launcher.opened, hasLength(choices.length));

      // Other contact links still open directly.
      await tester.tap(find.text(companyPhone.label));
      await tester.pumpAndSettle();
      expect(launcher.opened.last, companyPhone.url);
    }, variant: TargetPlatformVariant.only(platform));
  }
}
