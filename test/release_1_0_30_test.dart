import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:senet_takip/main.dart';
import 'package:senet_takip/models/app_models.dart';
import 'package:senet_takip/screens/admin/admin_dashboard_screen.dart';
import 'package:senet_takip/screens/auth/auth_screen.dart';
import 'package:senet_takip/screens/customer/iban_and_statement_sheets.dart';
import 'package:senet_takip/services/app_state.dart';
import 'package:senet_takip/services/portal_repository.dart';
import 'package:senet_takip/widgets/load_error_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fixtures/mehmet_customer.dart';

class _ReminderRepository implements PortalRepository {
  String? amountText;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #sendPaymentReminder) {
      amountText = invocation.namedArguments[#amountText] as String;
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

/// A saved sign-in of a test user, still valid for an hour.
String _savedSession() {
  String part(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final expires =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
      1000;
  return jsonEncode({
    'access_token':
        '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'test-user', 'exp': expires})}.${part('x')}',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expires,
    'refresh_token': 'test',
    'user': {
      'id': 'test-user',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00Z',
    },
  });
}

void main() {
  var profileRequests = 0;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:9',
      publishableKey: 'test',
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/profiles')) profileRequests++;
        throw http.ClientException('Connection refused', request.url);
      }),
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
    );
  });

  Future<void> phone(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  testWidgets('A failed start keeps the sign-in and can be tried again', (
    tester,
  ) async {
    await phone(tester);
    var attempts = 0;
    await tester.pumpWidget(
      SenetTakipApp(
        restoreRole: () async {
          if (++attempts < 3) {
            throw Exception('SocketException: https://secret.supabase.co');
          }
          return UserRole.customer;
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Bağlantı kurulamadı'), findsOneWidget);
    expect(find.byType(AuthScreen), findsNothing);
    expect(find.textContaining('supabase'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Yeniden dene'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Bağlantı kurulamadı'), findsOneWidget);

    await tester.tap(find.text('Yeniden dene'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(attempts, 3);
    expect(find.byType(LoadErrorView), findsNothing);
    expect(find.byType(MainShell), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Signing out from the failed start opens the sign-in screen', (
    tester,
  ) async {
    await phone(tester);
    await tester.pumpWidget(
      SenetTakipApp(restoreRole: () async => throw TimeoutException('x')),
    );
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Çıkış yap'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AuthScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('The saved sign-in survives a start without a connection', (
    tester,
  ) async {
    await phone(tester);
    final auth = Supabase.instance.client.auth;
    await tester.runAsync(() => auth.recoverSession(_savedSession()));
    await tester.pumpWidget(const SenetTakipApp());
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(seconds: 1));
    }
    expect(profileRequests, greaterThan(0));
    expect(auth.currentUser?.id, 'test-user');
    expect(find.text('Bağlantı kurulamadı'), findsOneWidget);
    expect(find.byType(AuthScreen), findsNothing);
    expect(find.textContaining('127.0.0.1'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      try {
        await auth.signOut(scope: SignOutScope.local);
      } catch (_) {}
    });
    expect(auth.currentUser, isNull);
  });

  for (final role in [UserRole.management, UserRole.customer]) {
    testWidgets('${role.name} sees a failed load instead of empty lists', (
      tester,
    ) async {
      await phone(tester);
      final client = Supabase.instance.client;
      await tester.runAsync(() => client.auth.recoverSession(_savedSession()));
      final state = AppState()..setRole(role);
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MainShell(appState: state, onLogout: () async {}),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Bilgiler yüklenemedi'), findsOneWidget);
      expect(find.text('Yeniden dene'), findsOneWidget);
      expect(find.textContaining('127.0.0.1'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        await client.removeAllChannels();
        try {
          await client.auth.signOut(scope: SignOutScope.local);
        } catch (_) {}
      });
      await tester.pump(const Duration(minutes: 1));
    });
  }

  testWidgets('Nobody signed in still starts at the sign-in screen', (
    tester,
  ) async {
    await phone(tester);
    await tester.pumpWidget(const SenetTakipApp());
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AuthScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('The statement shows today and hands over a real PDF', (
    tester,
  ) async {
    await phone(tester);
    const channel = MethodChannel('net.nfet.printing');
    MethodCall? shared;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'sharePdf') shared = call;
      return 1;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final state = demoFixture();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAccountStatementDialog(context, state),
              child: const Text('Aç'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Aç'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Tarih: ${formatDate(DateTime.now())}'),
      findsOneWidget,
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('PDF Ekstre İndir'));
      for (var i = 0; i < 100 && shared == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(shared, isNotNull);
    final arguments = shared!.arguments as Map;
    expect(arguments['name'], 'Demirturk-Hesap-Ekstresi.pdf');
    expect(
      String.fromCharCodes((arguments['doc'] as Uint8List).take(5)),
      '%PDF-',
    );
    expect(find.textContaining('indirildi'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A reminder asks for the unpaid part of a partly paid note', (
    tester,
  ) async {
    await phone(tester);
    final state = AppState()..setRole(UserRole.accounting);
    addTearDown(state.dispose);
    state.replaceBackendNotes([
      {
        'id': 'late',
        'customer_id': 'customer',
        'note_number': 'TEST-LATE',
        'installment_index': 1,
        'total_installments': 1,
        'amount': 700,
        'due_date': '2026-01-31',
        'status': 'overdue',
        'crm_plan_id': 'plan',
        'crm_paid_amount': 500,
      },
    ]);
    final repository = _ReminderRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AdminDashboardScreen(
            appState: state,
            activeTabIndex: 0,
            repository: repository,
            onPreviewCustomer: (_) {},
          ),
        ),
      ),
    );
    final button = find.text('Hatırlatma Gönder');
    await tester.scrollUntilVisible(
      button,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(repository.amountText, formatCurrency(200));
    expect(tester.takeException(), isNull);
  });
}
