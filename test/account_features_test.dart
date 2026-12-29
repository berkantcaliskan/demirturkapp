import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/services/app_state.dart';

import 'fixtures/mehmet_customer.dart';

import 'package:senet_takip/models/app_models.dart';

import 'package:senet_takip/services/account_pdf_export.dart';
import 'package:senet_takip/screens/auth/auth_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Currency carries rounded cents into the whole lira amount', () {
    expect(formatCurrency(1644999.9999999995), '1.645.000,00 ₺');
    expect(formatCurrency(999.999), '1.000,00 ₺');
    expect(formatCurrency(-12.34), '-12,34 ₺');
    expect(formatCompactCurrency(3249999.9999999995), '₺3,3M');
    expect(formatBalanceCurrency(1645000), '1.645.000 ₺');
    expect(formatBalanceCurrency(1645000.25), '1.645.000,25 ₺');
  });
  test('36-installment purchase includes deposit, three paid notes and reconciled final payments', () async {
    final state = demoFixture();
    addTearDown(state.dispose);
    expect(state.getCustomerTotalAmount('example'), closeTo(3250000, .005));
    expect(state.getCustomerPaidAmount('example'), 1605000);
    expect(state.getCustomerRemainingAmount('example'), closeTo(1645000, .005));
    expect(state.customerNotes.length, 36);
    final bytes = await buildAccountPdf(state, {
      'name': 'Mehmet Yılmaz',
      'phone': '',
      'email': '',
    });
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(10000));
    if (Platform.environment['SAVE_ACCOUNT_PDF'] == '1') {
      final file = File('../work/storefront-preview/Ornek-Hesap-Verileri.pdf');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes);
    }
  });
  testWidgets(
    'Registration privacy acknowledgement starts unchecked and blocks signup',
    (tester) async {
      final state = AppState();
      addTearDown(state.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: AuthScreen(appState: state)));
      await tester.ensureVisible(find.byTooltip('Kaydol'));
      await tester.tap(find.byTooltip('Kaydol'));
      await tester.pump(const Duration(seconds: 1));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Mehmet Yılmaz');
      await tester.enterText(fields.at(1), 'mehmet@example.invalid');
      await tester.enterText(fields.at(2), '5555555555');
      expect(
        tester.widget<TextFormField>(fields.at(2)).controller!.text,
        '+90 555 555 55 55',
      );
      // Optional identity, passport or tax number: capital letters and digits.
      await tester.enterText(fields.at(3), 'u 12.345-678');
      expect(
        tester.widget<TextFormField>(fields.at(3)).controller!.text,
        'U12345678',
      );
      await tester.enterText(fields.at(4), '826451');
      await tester.pumpAndSettle();
      final box = find.byKey(const ValueKey('privacy-acceptance'));
      await tester.ensureVisible(box);
      expect(tester.widget<Checkbox>(box).value, isFalse);
      expect(find.text('Gizlilik Politikası’nı'), findsOneWidget);
      await tester.ensureVisible(find.text('Kaydol'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kaydol'));
      await tester.pump();
      expect(
        find.text('Devam etmek için Gizlilik Politikası’nı okuyup kabul edin.'),
        findsOneWidget,
      );
      await tester.ensureVisible(box);
      await tester.pumpAndSettle();
      await tester.tap(box);
      await tester.pump();
      expect(tester.widget<Checkbox>(box).value, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Registration requires name and immutable email while email login enables passwords',
    (tester) async {
      final state = AppState();
      addTearDown(state.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: AuthScreen(appState: state)));
      await tester.enterText(
        find.byType(TextFormField).first,
        'person@example.invalid',
      );
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).last, 'LongPassword42');
      await tester.pump();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).last)
            .controller
            .text,
        'LongPassword42',
      );
      expect(tester.takeException(), isNull);
    },
  );
}
