import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/screens/chat/conversation_page.dart';
import 'package:senet_takip/services/portal_repository.dart';
import 'package:senet_takip/services/stored_file.dart';
import 'package:senet_takip/widgets/contract_document_button.dart';
import 'package:senet_takip/widgets/file_viewer.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _FileRepository extends PortalRepository {
  _FileRepository()
    : super(
        SupabaseClient(
          'https://example.invalid',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  final opened = <String>[];
  final extra = <Map<String, dynamic>>[];
  final incoming = StreamController<List<Map<String, dynamic>>>();

  @override
  String? get currentUserId => 'me';

  @override
  Future<List<Map<String, dynamic>>> loadTicketMessages(String id) async => [
    {
      'id': '1',
      'created_at': '2026-12-27T10:00:00',
      'sender_id': 'customer',
      'body': 'Dosya eklendi',
      'attachment_object_path': 'ticket/customer/1798392825943000_ev.png',
    },
    {
      'id': '2',
      'created_at': '2026-12-27T10:01:00',
      'sender_id': 'customer',
      'body': 'Listeyi de ekledim',
      'attachment_object_path': 'ticket/customer/1798392825944000_liste.xlsx',
    },
    ...extra,
  ];

  @override
  Stream<List<Map<String, dynamic>>> watchTicketMessages(String id) =>
      incoming.stream;

  @override
  Future<StoredFile> downloadTicketAttachment(String path) async {
    opened.add(path);
    return StoredFile(name: StoredFile.displayName(path), bytes: _png);
  }

  @override
  Future<StoredFile> downloadContractDocument(
    String customerId, {
    bool pending = false,
  }) async => throw const SocketException(
    'Failed host lookup: https://example.supabase.co',
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  test('Names and types come from the stored path', () {
    expect(StoredFile.displayName('a/b/1798392825943000_ev.png'), 'ev.png');
    expect(StoredFile.displayName('2026_plan.pdf'), '2026_plan.pdf');
    expect(StoredFile.kindOf('a/B.JPG'), StoredFileKind.image);
    expect(StoredFile.kindOf('a/b.pdf'), StoredFileKind.pdf);
    expect(StoredFile.kindOf('a/b.docx'), StoredFileKind.other);
    expect(
      StoredFile(name: 'dekont', bytes: ascii.encode('%PDF-1.7')).kind,
      StoredFileKind.pdf,
    );
  });

  test('No screen hands a Storage link to a browser', () {
    final sources = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    for (final file in sources) {
      final code = file.readAsStringSync();
      expect(code, isNot(contains('createSignedUrl')), reason: file.path);
      expect(code, isNot(contains('getPublicUrl')), reason: file.path);
    }
  });

  testWidgets('Photos show in the chat and open inside the app', (
    tester,
  ) async {
    final repository = _FileRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: ConversationPage(
          repository: repository,
          ticketId: 'ticket',
          title: 'Örnek Müşteri',
        ),
      ),
    );
    await _settle(tester);
    // The filler text of a file sent alone is not shown; only photos and PDFs
    // are fetched before they are opened.
    expect(find.text('Dosya eklendi'), findsNothing);
    expect(find.text('Listeyi de ekledim'), findsOneWidget);
    expect(find.text('liste.xlsx'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(repository.opened, hasLength(1));

    // A new message must not make the photo load again.
    repository.extra.add({
      'id': '3',
      'created_at': '2026-12-27T10:02:00',
      'sender_id': 'me',
      'body': 'Teşekkürler',
    });
    repository.incoming.add(const []);
    await _settle(tester);
    expect(find.text('Teşekkürler'), findsOneWidget);
    expect(repository.opened, hasLength(1));

    await tester.tap(find.byType(Image));
    await _settle(tester);
    expect(find.byType(FileViewerPage), findsOneWidget);
    expect(find.text('ev.png'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A PDF lists its pages; other types offer saving', (
    tester,
  ) async {
    Widget viewer(String name) => MaterialApp(
      home: FileViewerPage(
        key: ValueKey(name),
        title: name,
        load: () async => StoredFile(name: name, bytes: Uint8List(4)),
        pdfPages: (_) => Stream.fromIterable([_png, _png]),
      ),
    );
    await tester.pumpWidget(viewer('sozlesme.pdf'));
    await _settle(tester);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == 'Sayfa 1',
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(viewer('plan.docx'));
    await _settle(tester);
    expect(find.text('Telefona kaydet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A failed file never shows the server address', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContractDocumentButton(
            repository: _FileRepository(),
            customerId: 'customer',
          ),
        ),
      ),
    );
    await tester.tap(find.text('Sözleşmeyi gör'));
    await _settle(tester);
    expect(find.text('Tekrar dene'), findsOneWidget);
    expect(find.textContaining('supabase'), findsNothing);
    expect(find.textContaining('https://'), findsNothing);
  });
}
