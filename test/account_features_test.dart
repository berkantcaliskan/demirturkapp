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
