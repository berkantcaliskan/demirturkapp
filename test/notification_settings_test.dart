import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/screens/customer/notification_settings_page.dart';
import 'package:senet_takip/services/portal_repository.dart';
import 'package:senet_takip/widgets/app_text_size.dart';
import 'package:senet_takip/widgets/pill_shape.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Repository extends PortalRepository {
  _Repository(this.stored)
    : super(
        SupabaseClient(
          'https://example.invalid',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  final Map<String, dynamic> stored;
  bool offline = false;

  @override
  Future<Map<String, dynamic>> loadUserPreferences() async =>
      offline ? throw const SocketException('offline') : {...stored};

  @override
  Future<void> saveUserPreferences(Map<String, dynamic> settings) async =>
      offline ? throw const SocketException('offline') : stored.addAll(settings);
}

const _labels = [
  'Satış danışmanımdan gelen mesajlar',
  'Muhasebe departmanından gelen mesajlar',
  'Hızlı iletişimden gelen mesajlar',
  'Yaklaşan ödeme hatırlatmaları',
  'Geciken ödeme uyarıları',
  'Dekont ve ödeme onayı bildirimleri',
];

void main() {
  setUpAll(() async {
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load(
            'packages/cupertino_icons/assets/CupertinoIcons.ttf',
          ),
        ))
        .load();
  });

  final key = GlobalKey();
  Future<void> show(
    WidgetTester tester,
    _Repository repository, {
    Brightness brightness = Brightness.light,
    AppTextSize size = AppTextSize.medium,
    double width = 390,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: withQuietTouch(
            ThemeData(brightness: brightness, fontFamily: 'Inter'),
          ),
          builder: (context, child) => AppTextScale(size: size, child: child!),
          home: NotificationSettingsPage(
            repository: repository,
            onPhonePermission: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester, String label) => tester
      .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, label))
      .value;

  for (final brightness in Brightness.values) {
    testWidgets('Six choices, on unless switched off, ${brightness.name}', (
      tester,
    ) async {
      final repository = _Repository({'notify_message_finance': false});
      await show(tester, repository, brightness: brightness);
      for (final label in _labels) {
        expect(isOn(tester, label), label != _labels[1], reason: label);
      }
      await tester.tap(find.text(_labels[4]));
      await tester.pumpAndSettle();
      expect(isOn(tester, _labels[4]), isFalse);
      expect(repository.stored, {
        'notify_message_finance': false,
        'notify_payment_overdue': false,
      });
      expect(tester.takeException(), isNull);
      if (Platform.environment['CAPTURE_NOTIFICATIONS'] == '1') {
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File(
            'build/preview/bildirim-ayarlari-${brightness.name}.png',
          );
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    });
  }

  testWidgets('A choice that was not saved goes back', (tester) async {
    final repository = _Repository({});
    await show(tester, repository);
    repository.offline = true;
    await tester.tap(find.text(_labels[0]));
    await tester.pumpAndSettle();
    expect(isOn(tester, _labels[0]), isTrue);
    expect(find.textContaining('kaydedilemedi'), findsOneWidget);
  });

  testWidgets('Choices that did not load are not shown as on', (tester) async {
    final repository = _Repository({'notify_message_general': false})
      ..offline = true;
    await show(tester, repository);
    expect(find.byType(SwitchListTile), findsNothing);
    repository.offline = false;
    await tester.tap(find.text('Tekrar dene'));
    await tester.pumpAndSettle();
    expect(isOn(tester, _labels[2]), isFalse);
  });

  testWidgets('Fits a narrow phone with large text', (tester) async {
    await show(tester, _Repository({}), size: AppTextSize.large, width: 320);
    expect(tester.takeException(), isNull);
  });
}
