import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/models/app_models.dart';
import 'package:senet_takip/screens/admin/admin_support_inbox_screen.dart';
import 'package:senet_takip/screens/chat/conversation_page.dart';
import 'package:senet_takip/screens/customer/customer_support_screen.dart';
import 'package:senet_takip/screens/customer/iban_and_statement_sheets.dart';
import 'package:senet_takip/services/app_state.dart';
import 'package:senet_takip/services/live_feed.dart';
import 'package:senet_takip/services/portal_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _message(String body, {String sender = 'customer'}) => {
  'id': body,
  'created_at': '2026-12-29T10:00:00',
  'sender_id': sender,
  'body': body,
  'sender_name': 'Örnek Müşteri',
  'sender_is_staff': sender != 'customer',
};

Map<String, dynamic> _ticket(
  String id,
  String channel, {
  String? closedAt,
  bool written = true,
}) => {
  'id': id,
  'channel': channel,
  'is_quick_conversation': channel == 'general',
  'updated_at': '2026-12-29T10:00:00Z',
  'closed_at': closedAt,
  'customer': {'full_name': 'Müşteri $id'},
  'ticket_messages': [if (written) _message('Son mesaj $id')],
};

class _Repository extends PortalRepository {
  _Repository()
    : super(
        SupabaseClient(
          'https://example.invalid',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  List<Map<String, dynamic>> tickets = [];
  List<Map<String, dynamic>> messages = [];
  List<Map<String, dynamic>> notifications = [];
  final readTickets = <String>[];
  final readNotifications = <String>[];
  bool offline = false;

  /// One controller for every time the app started listening.
  final streams = <StreamController<List<Map<String, dynamic>>>>[];

  Stream<List<Map<String, dynamic>>> _open() {
    final controller = StreamController<List<Map<String, dynamic>>>();
    streams.add(controller);
    return controller.stream;
  }

  @override
  String? get currentUserId => 'me';

  @override
  Future<List<Map<String, dynamic>>> loadMyTickets() async =>
      offline ? throw TimeoutException('offline') : [...tickets];

  @override
  Stream<List<Map<String, dynamic>>> watchMyTickets() => _open();

  @override
  Future<List<Map<String, dynamic>>> loadTicketMessages(String id) async =>
      offline ? throw TimeoutException('offline') : [...messages];

  @override
  Stream<List<Map<String, dynamic>>> watchTicketMessages(String id) => _open();

  @override
  Future<void> sendTicketMessage({
    required String ticketId,
    required String body,
    String? attachmentObjectPath,
  }) async => offline
      ? throw TimeoutException('offline')
      : messages.add(_message(body, sender: 'me'));

  @override
  Future<List<Map<String, dynamic>>> loadMyNotifications() async => [
    ...notifications,
  ];

  @override
  Future<void> markTicketNotificationsRead(String ticketId) async =>
      readTickets.add(ticketId);

  @override
  Future<void> markNotificationsRead(Iterable<String> ids) async =>
      readNotifications.addAll(ids);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> _open(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
  await _settle(tester);
}

/// What supabase does when its own reload fails: an error, then the end.
Future<void> _breakStream(_Repository repository) async {
  repository.streams.last.addError(TimeoutException('offline'));
  unawaited(repository.streams.last.close());
}

void main() {
  testWidgets('A chat keeps receiving after its live connection ended', (
    tester,
  ) async {
    final repository = _Repository()..messages = [_message('İlk')];
    await _open(
      tester,
      ConversationPage(repository: repository, ticketId: 't', title: 'Sohbet'),
    );
    expect(find.text('İlk'), findsOneWidget);
    expect(repository.readTickets, ['t']);

    await _breakStream(repository);
    await tester.pump(const Duration(seconds: 3));
    expect(repository.streams, hasLength(2));
    repository.messages.add(_message('İkinci'));
    repository.streams.last.add(const []);
    await _settle(tester);
    expect(find.text('İkinci'), findsOneWidget);
    expect(repository.readTickets, ['t', 't']);
  });

  testWidgets('A chat that could not load says so and can be retried', (
    tester,
  ) async {
    final repository = _Repository()
      ..messages = [_message('Merhaba')]
      ..offline = true;
    await _open(
      tester,
      ConversationPage(repository: repository, ticketId: 't', title: 'Sohbet'),
    );
    expect(find.text('Mesajlaşmayı başlatın.'), findsNothing);
    expect(find.text('Tekrar dene'), findsOneWidget);
    expect(repository.readTickets, isEmpty);
    repository.offline = false;
    await tester.tap(find.text('Tekrar dene'));
    await _settle(tester);
    expect(find.text('Merhaba'), findsOneWidget);
  });

  testWidgets('A sent message shows at once; a failed one stays in the box', (
    tester,
  ) async {
    final repository = _Repository()..messages = [_message('Merhaba')];
    await _open(
      tester,
      ConversationPage(repository: repository, ticketId: 't', title: 'Sohbet'),
    );
    final field = find.byType(CupertinoTextField);
    await tester.enterText(field, 'Buyurun');
    await tester.tap(find.bySemanticsLabel('Gönder'));
    await _settle(tester);
    expect(find.text('Buyurun'), findsOneWidget);
    expect(tester.widget<CupertinoTextField>(field).controller!.text, isEmpty);

    repository.offline = true;
    await tester.enterText(field, 'Gitmedi');
    await tester.tap(find.bySemanticsLabel('Gönder'));
    await _settle(tester);
    expect(tester.widget<CupertinoTextField>(field).controller!.text, 'Gitmedi');
  });

  testWidgets('Writing for another account leaves the own bell alone', (
    tester,
  ) async {
    final repository = _Repository()..messages = [_message('Merhaba')];
    await _open(
      tester,
      ConversationPage(
        repository: repository,
        ticketId: 't',
        title: 'Sohbet',
        readerId: 'other',
        onSendText: (_) async {},
      ),
    );
    expect(find.text('Merhaba'), findsOneWidget);
    expect(repository.readTickets, isEmpty);
  });

  testWidgets('The staff list names channels, skips empty chats and recovers', (
    tester,
  ) async {
    final repository = _Repository()
      ..tickets = [
        _ticket('a', 'general'),
        _ticket('b', 'finance'),
        _ticket('c', 'advisor'),
        _ticket('d', 'finance', written: false),
      ];
    await _open(tester, AdminSupportInboxScreen(repository: repository));
    for (final text in ['Genel sohbet', 'Muhasebe', 'Satış danışmanı']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.text('Müşteri d'), findsNothing);

    // A push in the foreground reloads the list on its own.
    repository.tickets.add(_ticket('e', 'finance'));
    LiveFeed.refreshAll();
    await _settle(tester);
    expect(find.text('Müşteri e'), findsOneWidget);

    await _breakStream(repository);
    await tester.pump(const Duration(seconds: 3));
    repository.tickets.add(_ticket('f', 'finance'));
    repository.streams.last.add(const []);
    await _settle(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await _settle(tester);
    expect(find.text('Müşteri f'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Returning to the app reloads the staff list', (tester) async {
    final repository = _Repository();
    await _open(tester, AdminSupportInboxScreen(repository: repository));
    repository.tickets.add(_ticket('a', 'finance'));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await _settle(tester);
    expect(find.text('Müşteri a'), findsOneWidget);
  });

  testWidgets('A notification opens a closed chat without a message box', (
    tester,
  ) async {
    final repository = _Repository()
      ..messages = [_message('Eski mesaj')]
      ..tickets = [
        _ticket('a', 'general', closedAt: '2026-12-29T11:00:00Z'),
      ];
    await _open(
      tester,
      AdminSupportInboxScreen(repository: repository, initialTicketId: 'a'),
    );
    expect(find.text('Eski mesaj'), findsOneWidget);
    expect(find.byType(CupertinoTextField), findsNothing);
  });

  testWidgets('A notification of a deleted chat explains itself', (
    tester,
  ) async {
    await _open(
      tester,
      AdminSupportInboxScreen(repository: _Repository(), initialTicketId: 'x'),
    );
    expect(find.text('Bu sohbet müşteri tarafından silinmiş.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    final state = AppState();
    addTearDown(state.dispose);
    await _open(
      tester,
      CustomerSupportScreen(
        appState: state,
        repository: _Repository(),
        initialTicketId: 'x',
      ),
    );
    expect(find.text('Bu sohbet bitirilmiş ya da silinmiş.'), findsOneWidget);
  });

  for (final (channel, title) in [
    ('general', 'Şirket yetkilisi'),
    ('finance', 'Muhasebe'),
    ('advisor', null),
  ]) {
    testWidgets('A customer notification opens the $channel chat', (
      tester,
    ) async {
      final state = AppState();
      addTearDown(state.dispose);
      final repository = _Repository()
        ..messages = [_message('Yanıt', sender: 'staff')]
        ..tickets = [_ticket('a', channel)];
      await _open(
        tester,
        CustomerSupportScreen(
          appState: state,
          repository: repository,
          initialTicketId: 'a',
        ),
      );
      final page = tester.widget<ConversationPage>(
        find.byType(ConversationPage),
      );
      expect(page.ticketId, 'a');
      if (title != null) expect(page.title, title);
      expect(find.text('Yanıt'), findsOneWidget);
      expect(repository.readTickets, ['a']);
    });
  }

  testWidgets('A message in the bell opens its chat and stays unread until then', (
    tester,
  ) async {
    final state = AppState();
    addTearDown(state.dispose);
    final repository = _Repository()
      ..notifications = [
        // Staff rows: no type column, the type is inside `data`.
        {
          'id': 'n1',
          'title': 'Muhasebe: yeni mesaj',
          'body': 'Örnek Müşteri size mesaj gönderdi.',
          'created_at': '2026-12-29T10:00:00Z',
          'is_read': false,
          'ticket_id': 'a',
          'data': {'type': 'message', 'ticket_id': 'a'},
        },
        {
          'id': 'n2',
          'title': 'Ödemeniz onaylandı',
          'body': 'Senet onaylandı.',
          'created_at': '2026-12-29T09:00:00Z',
          'is_read': false,
          'type': 'approved',
        },
      ];
    AppNotification? opened;
    await _open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showNotificationsSheet(
            context,
            state,
            repository: repository,
            onOpen: (item) => opened = item,
          ),
          child: const Text('Zil'),
        ),
      ),
    );
    await tester.tap(find.text('Zil'));
    await _settle(tester);
    expect(repository.readNotifications, isEmpty);
    await tester.tap(find.text('Örnek Müşteri size mesaj gönderdi.'));
    await _settle(tester);
    expect(opened?.ticketId, 'a');
    expect(opened?.type, 'message');
    expect(repository.readNotifications, ['n2']);
    expect(tester.takeException(), isNull);
  });

  test('An older answer never replaces a newer one', () async {
    final answers = <Completer<int>>[];
    final shown = <int>[];
    final feed = LiveFeed<int>(
      load: () {
        answers.add(Completer<int>());
        return answers.last.future;
      },
      watch: () => const Stream.empty(),
      onData: shown.add,
    );
    unawaited(feed.refresh());
    await pumpEventQueue();
    // Changes that arrive during a load repeat it once it has finished.
    unawaited(feed.refresh());
    unawaited(feed.refresh());
    await pumpEventQueue();
    expect(answers, hasLength(1));
    answers[0].complete(1);
    await pumpEventQueue();
    answers[1].complete(2);
    await pumpEventQueue();
    expect(shown, [1, 2]);
    expect(answers, hasLength(2));
    feed.dispose();
    await feed.refresh();
    expect(answers, hasLength(2));
  });
}
