import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/services/backend_config.dart';
import 'package:senet_takip/services/push_notification_service.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('sends only platform names the server accepts', () {
    final accepted = RegExp(r"p_platform not in \(([^)]*)\)")
        .firstMatch(
          File(
            'supabase/migrations/20261122110114_push_delivery_and_payment_reminders.sql',
          ).readAsStringSync(),
        )!
        .group(1)!;
    final names = [
      pushPlatformName(isWeb: false, platform: TargetPlatform.iOS),
      pushPlatformName(isWeb: false, platform: TargetPlatform.android),
      pushPlatformName(isWeb: true, platform: TargetPlatform.iOS),
    ];
    expect(names, ['ios', 'android', 'web']);
    for (final name in names) {
      expect(accepted, contains("'$name'"));
    }
  });

  test('waits for a late APNs token', () async {
    var reads = 0;
    final ready = await waitForApnsToken(
      () async => ++reads < 3 ? null : 'token',
      interval: Duration.zero,
    );
    expect(ready, isTrue);
    expect(reads, 3);
  });

  test('gives up when no APNs token arrives', () async {
    var reads = 0;
    final ready = await waitForApnsToken(
      () async {
        reads++;
        return null;
      },
      attempts: 4,
      interval: Duration.zero,
    );
    expect(ready, isFalse);
    expect(reads, 4);
  });

  test('iOS never uses the Android or web Firebase app', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final ios = FirebaseBackendConfig.fromEnvironment();
    expect(ios.appId, anyOf(isEmpty, contains(':ios:')));
    expect(ios.isConfigured, ios.appId.isNotEmpty && ios.apiKey.isNotEmpty);
    expect(ios.iosBundleId, 'com.sirket.senettakip.senetTakip');

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final android = FirebaseBackendConfig.fromEnvironment();
    expect(android.isConfigured, isTrue);
    expect(android.appId, contains(':android:'));
    expect(android.iosBundleId, isEmpty);
  });
}
