import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/models/app_release.dart';
import 'package:senet_takip/widgets/about_card.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf')))
        .load();
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
  });

  test('Shown version and notes match the build and the App Store text', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([\d.]+)\+',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1);
    expect(appReleases.first.version, version);
    expect(
      File('fastlane/release_notes.txt')
          .readAsLinesSync()
          .where((line) => line.trim().isNotEmpty)
          .toList(),
      [for (final note in appReleases.first.notes) '• $note'],
    );
  });

  test('Only the two management accounts see the history', () {
    expect(canSeeReleaseHistory('Y202600/BER'), isTrue);
    expect(canSeeReleaseHistory('Y202600/MUR'), isTrue);
    for (final id in [null, '', 'Y202601/MUR', 'Y202602/XXX', 'SD202602/HAZ', 'M202600/OZL']) {
      expect(canSeeReleaseHistory(id), isFalse);
    }
  });

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('About card at ${brightness.name} scale $scale', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(360, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final key = GlobalKey();
        Widget app(bool history) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: brightness, fontFamily: 'Inter'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: RepaintBoundary(
            key: key,
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: AboutCard(showHistory: history),
              ),
            ),
          ),
        );
        Future<void> capture(String name) async {
          if (Platform.environment['CAPTURE_ABOUT'] != '1' || scale != 1) {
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
            final file = File('build/preview/$name-${brightness.name}.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        await tester.pumpWidget(app(false));
        expect(
          find.text('Demirtürk Mobil · Sürüm ${appReleases.first.version}'),
          findsOneWidget,
        );
        expect(find.text('• ${appReleases.first.notes.first}'), findsOneWidget);
        expect(find.text('Geçmiş sürümler'), findsNothing);
        await capture('hakkinda-musteri');

        await tester.pumpWidget(app(true));
        expect(find.text('Sürüm 1.0.22'), findsNothing);
        await tester.tap(find.text('Geçmiş sürümler'));
        await tester.pumpAndSettle();
        for (final release in appReleases.skip(1)) {
          expect(find.text('Sürüm ${release.version}'), findsOneWidget);
        }
        await capture('hakkinda-yonetim');
        await tester.tap(find.text('Geçmiş sürümler'));
        await tester.pumpAndSettle();
        expect(find.text('Sürüm 1.0.22'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
