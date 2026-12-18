import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/services/app_state.dart';
import 'package:senet_takip/services/portal_repository.dart';
import 'package:senet_takip/widgets/crm_contract_claim_card.dart';
import 'package:senet_takip/widgets/crm_transfer_review_sheet.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeTransferRepository extends PortalRepository {
  FakeTransferRepository({this.status = CrmClaimStatus.none, this.results = const []})
    : super(
        SupabaseClient(
          'https://example.invalid',
          'test',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
  final CrmClaimStatus status;
  final List<String> results;
  final claims = <String>[];
  final links = <String>[];

  @override
  Future<CrmClaimStatus> loadCrmClaimStatus() async => status;

  @override
  Future<String> claimCrmContract(String nationalId) async {
    claims.add(nationalId);
    return results[claims.length - 1];
  }

  @override
  Future<List<Map<String, dynamic>>> loadCrmTransfers() async => [
    {
      'recordId': 'record-1',
      'fullName': 'Ayşe Aktarım',
      'phone': '+905551112233',
      'nationalIdSuffix': '8901',
      'contractNumber': 'CRM-0001',
      'projectName': 'Proje',
      'unitLabel': 'A-1',
      'failedClaims': 5,
      'locked': true,
      'reviewReason': null,
      'candidates': [
        {
          'customerId': 'customer-1',
          'fullName': 'Ayşe',
          'phone': '+905551112233',
          'contractNumber': null,
        },
      ],
    },
  ];

  @override
  Future<void> linkCrmTransfer({
    required String recordId,
    required String customerId,
  }) async {
    links.add('$recordId>$customerId');
  }
}

const claimable = CrmClaimStatus(claimable: true, locked: false, review: false);
Finder get claimButton => find.byWidgetPredicate((widget) => widget is FilledButton);

Future<int> pumpCard(WidgetTester tester, FakeTransferRepository repository) async {
  var linked = 0;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CrmContractClaimCard(
          repository: repository,
          onLinked: () async => linked++,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return linked;
}

void main() {
  test('Claim status parsing is defensive', () {
    final status = CrmClaimStatus.fromJson({'claimable': true, 'locked': 'yes'});
    expect(status.claimable, isTrue);
    expect(status.locked, isFalse);
    expect(CrmClaimStatus.fromJson(null).visible, isFalse);
    expect(crmTransferReasonText('contract_number_conflict'), contains('sözleşme numarası'));
    expect(crmTransferReasonText('identity_missing'), contains('T.C.'));
    expect(crmTransferReasonText('unknown'), isNull);
  });

  test('The sign-up number is used once and forgotten with the session', () {
    final state = AppState();
    addTearDown(state.dispose);
    state.registrationNationalId = '12345678901';
    expect(state.takeRegistrationNationalId(), '12345678901');
    expect(state.takeRegistrationNationalId(), isNull);
    state.registrationNationalId = '12345678901';
    state.clearSessionData();
    expect(state.takeRegistrationNationalId(), isNull);
  });

  testWidgets('Card stays hidden without a claimable transfer', (tester) async {
    await pumpCard(tester, FakeTransferRepository());
    expect(find.text('Kaydınız hazır'), findsNothing);
  });

  testWidgets('Only 10-11 digit numbers can be submitted; a mismatch shows a clear message', (tester) async {
    final repository = FakeTransferRepository(status: claimable, results: ['not_found', 'locked']);
    await pumpCard(tester, repository);
    expect(find.text('Kaydınız hazır'), findsOneWidget);
    final field = find.byKey(const ValueKey('crm-claim-national-id'));
    expect(tester.widget<TextField>(field).keyboardType, TextInputType.number);

    await tester.enterText(field, '12ab3456789');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, '123456789');
    expect(tester.widget<FilledButton>(claimButton).onPressed, isNull);

    await tester.enterText(field, '12345678901');
    await tester.pump();
    await tester.tap(claimButton);
    await tester.pumpAndSettle();
    expect(repository.claims, ['12345678901']);
    expect(find.textContaining('Bilgiler eşleşmedi'), findsOneWidget);

    await tester.tap(claimButton);
    await tester.pumpAndSettle();
    expect(find.textContaining('Çok fazla deneme yapıldı.'), findsOneWidget);
    expect(find.byKey(const ValueKey('crm-claim-national-id')), findsNothing);
  });

  testWidgets('A successful claim refreshes the customer state', (tester) async {
    final repository = FakeTransferRepository(status: claimable, results: ['linked']);
    var linked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CrmContractClaimCard(
            repository: repository,
            onLinked: () async => linked++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('crm-claim-national-id')), '1234567890');
    await tester.pump();
    await tester.tap(claimButton);
    await tester.pumpAndSettle();
    expect(linked, 1);
    expect(find.text('Kaydınız hazır'), findsNothing);
  });

  testWidgets('Finance staff see locked transfers and link them after confirming identity', (tester) async {
    final repository = FakeTransferRepository();
    await tester.binding.setSurfaceSize(const Size(430, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: CrmTransferReviewSheet(repository: repository))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ayşe Aktarım · +905551112233'), findsOneWidget);
    expect(find.textContaining('24 saat kilitli'), findsOneWidget);
    expect(find.byTooltip('Listeyi yenile'), findsOneWidget);

    await tester.tap(find.text('Bağla'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kimliği kontrol ettim, bağla'));
    await tester.pumpAndSettle();
    expect(repository.links, ['record-1>customer-1']);
    expect(find.text('Bağlanmayı bekleyen aktarım yok.'), findsOneWidget);
  });
}
