import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:senet_takip/screens/admin/admin_support_inbox_screen.dart';
import 'package:senet_takip/screens/chat/chat_timeline.dart';
import 'package:senet_takip/screens/chat/conversation_page.dart';
import 'package:senet_takip/screens/customer/customer_support_screen.dart';
import 'package:senet_takip/services/app_state.dart';
import 'package:senet_takip/services/portal_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _messages = [
  {'id': '1', 'created_at': '2025-12-30T10:00:05', 'sender_id': 'customer', 'body': 'Merhaba, bilgi alabilir miyim?', 'sender_name': 'Örnek Müşteri', 'sender_is_staff': false},
  {'id': '2', 'created_at': '2026-12-26T20:20:01', 'sender_id': 'colleague', 'body': 'Merhabalar', 'sender_name': 'Deniz Danışman', 'sender_is_staff': true},
  {'id': '3', 'created_at': '2026-12-26T20:20:59', 'sender_id': 'colleague', 'body': 'Hemen bakıyorum', 'sender_name': 'Deniz Danışman', 'sender_is_staff': true},
  {'id': '4', 'created_at': '2026-12-26T20:21:00', 'sender_id': 'me', 'body': 'Kaydınızı buldum', 'sender_name': 'Ben', 'sender_is_staff': true},
  {'id': '5', 'created_at': '2026-12-27T09:05:00', 'sender_id': 'customer', 'body': 'Teşekkürler', 'sender_name': 'Örnek Müşteri', 'sender_is_staff': false},
];

SupabaseClient _client([http.Client? httpClient]) => SupabaseClient(
  'https://example.invalid',
  'test',
  httpClient: httpClient,
  authOptions: const AuthClientOptions(autoRefreshToken: false),
);

class _ChatRepository extends PortalRepository {
  _ChatRepository(this.reader) : super(_client());

  final String reader;

  @override
  String? get currentUserId => reader;

  @override
  Future<List<Map<String, dynamic>>> loadMyTickets() async => [
    {
      'id': 'ticket',
      'channel': 'general',
      'is_quick_conversation': true,
      'updated_at': '2026-12-27T10:00:00Z',
      'customer': {'full_name': 'Örnek Müşteri'},
      'ticket_messages': [_messages.last],
    },
  ];

  @override
  Stream<List<Map<String, dynamic>>> watchMyTickets() => const Stream.empty();

  @override
  Future<List<Map<String, dynamic>>> loadTicketMessages(String id) async =>
      _messages;

  @override
  Stream<List<Map<String, dynamic>>> watchTicketMessages(String id) =>
      const Stream.empty();
}

Future<void> _show(WidgetTester tester, Widget screen, String name) async {
  await tester.binding.setSurfaceSize(const Size(390, 780));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Inter'),
        home: Scaffold(body: screen),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  if (Platform.environment['CAPTURE_CHAT'] != '1') return;
  await tester.runAsync(() async {
    final image =
        await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/preview/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf')))
          .load();
    }
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')
          ..addFont(
            rootBundle.load(
              'packages/cupertino_icons/assets/CupertinoIcons.ttf',
            ),
          ))
        .load();
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf')))
        .load();
  });

  test('Only the first bubble of another person carries a name', () {
    expect(
      [for (var i = 0; i < _messages.length; i++) messageSenderLabel(_messages, i, 'me')],
      ['Örnek Müşteri', 'Deniz Danışman', null, null, 'Örnek Müşteri'],
    );
  });

  test('Times close each minute; days carry the year only when it differs', () {
    final now = DateTime(2026, 12, 27, 12);
    expect(
      [for (var i = 0; i < _messages.length; i++) messageTimeLabel(_messages, i)],
      ['10:00', null, '20:20', '20:21', '09:05'],
    );
    expect(
      [for (var i = 0; i < _messages.length; i++) messageDayLabel(_messages, i, now)],
      ['30 Aralık 2025', 'Dün', null, null, 'Bugün'],
    );
    expect(messageDayLabel(_messages, 1, DateTime(2026, 12, 31)), '26 Aralık');
    expect(messageDayLabel(_messages, 1, DateTime(2027, 1, 5)), '26 Aralık 2026');
  });

  for (final serverHasNames in [true, false]) {
    test('Messages load oldest first, names on server: $serverHasNames', () async {
      Uri? query;
      final repository = PortalRepository(
        _client(
          MockClient((request) async {
            http.Response json(Object body, [int status = 200]) =>
                http.Response(
                  jsonEncode(body),
                  status,
                  request: request,
                  headers: {'content-type': 'application/json; charset=utf-8'},
                );
            if (request.url.path.endsWith('/rpc/ticket_senders')) {
              return serverHasNames
                  ? json([
                      {'sender_id': 'a', 'sender_name': 'Deniz', 'is_staff': true},
                    ])
                  : json({'code': 'PGRST202', 'message': 'missing'}, 404);
            }
            query = request.url;
            return json([
              {'id': '1', 'sender_id': 'a', 'body': 'Merhaba'},
            ]);
          }),
        ),
      );
      final rows = await repository.loadTicketMessages('ticket');
      expect(query!.queryParameters['order'], startsWith('created_at.asc'));
      expect(rows.single['body'], 'Merhaba');
      expect(rows.single['sender_name'], serverHasNames ? 'Deniz' : null);
    });
  }

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;
  double left(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dx;

  testWidgets('Staff can tell the customer, colleagues and themselves apart', (
    tester,
  ) async {
    await _show(
      tester,
      AdminSupportInboxScreen(
        repository: _ChatRepository('me'),
        initialTicketId: 'ticket',
      ),
      'sohbet-ekip',
    );
    expect(top(tester, 'Merhabalar'), lessThan(top(tester, 'Hemen bakıyorum')));
    expect(
      top(tester, 'Hemen bakıyorum'),
      lessThan(top(tester, 'Kaydınızı buldum')),
    );
    expect(find.text('Deniz Danışman'), findsOneWidget);
    expect(left(tester, 'Merhabalar'), greaterThan(195));
    expect(left(tester, 'Merhaba, bilgi alabilir miyim?'), lessThan(60));
    // The time sits outside the bubble, at its lower left.
    expect(top(tester, '20:21'), greaterThan(top(tester, 'Kaydınızı buldum')));
    expect(
      left(tester, '20:21'),
      lessThan(left(tester, 'Kaydınızı buldum')),
    );
    // A page of its own: the inbox behind it is fully covered.
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.getSize(find.byType(ConversationPage)), const Size(390, 780));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Customers see who answered, oldest message first', (
    tester,
  ) async {
    final state = AppState();
    addTearDown(state.dispose);
    await _show(
      tester,
      CustomerSupportScreen(
        appState: state,
        repository: _ChatRepository('customer'),
        initialTicketId: 'ticket',
      ),
      'sohbet-musteri',
    );
    expect(find.text('Deniz Danışman'), findsOneWidget);
    expect(find.text('Örnek Müşteri'), findsNothing);
    expect(
      top(tester, 'Merhaba, bilgi alabilir miyim?'),
      lessThan(top(tester, 'Teşekkürler')),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('The message box moves above the keyboard', (tester) async {
    addTearDown(tester.view.reset);
    final state = AppState();
    addTearDown(state.dispose);
    await _show(
      tester,
      CustomerSupportScreen(
        appState: state,
        repository: _ChatRepository('customer'),
        initialTicketId: 'ticket',
      ),
      'sohbet-klavye-kapali',
    );
    final field = find.byType(CupertinoTextField);
    final before = tester.getBottomLeft(field).dy;
    tester.view.viewInsets = FakeViewPadding(
      bottom: 300 * tester.view.devicePixelRatio,
    );
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(780 - 300));
    expect(tester.getBottomLeft(field).dy, lessThan(before));
    // The newest message stays in view too.
    expect(
      tester.getBottomLeft(find.text('Teşekkürler')).dy,
      lessThan(tester.getTopLeft(field).dy),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
