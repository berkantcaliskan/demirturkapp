import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:senet_takip/widgets/app_text_size.dart';
import 'package:senet_takip/widgets/customer_installment_list.dart';

import 'fixtures/mehmet_customer.dart';

void main() {
  testWidgets(
    'Text choices preserve system accessibility scaling and use medium by default',
    (tester) async {
      final state = demoFixture();
      addTearDown(state.dispose);
      expect(state.textSize, AppTextSize.medium);
      double rendered = 0;
      for (final size in AppTextSize.values) {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: AppTextScale(
              size: size,
              child: Builder(
                builder: (context) {
                  rendered = MediaQuery.textScalerOf(context).scale(20);
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        expect(rendered, closeTo(30 * size.factor, .001));
      }
      expect(AppTextSize.fromSetting('unknown'), AppTextSize.medium);
    },
  );
  testWidgets(
    'Five visible notes include paid dates and upcoming months; all 36 remain reachable',
    (tester) async {
      final state = demoFixture();
      addTearDown(state.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CustomerInstallmentList(
                customer: state.currentCustomer,
                notes: state.customerNotes,
              ),
            ),
          ),
        ),
      );
      Finder rows() => find.byWidgetPredicate(
        (w) =>
            w is Padding &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('installment-'),
      );
      expect(rows(), findsNWidgets(5));
      expect(find.text('Ödendi'), findsNWidgets(3));
      expect(find.text('13.12.2026 · 4/36'), findsOneWidget);
      expect(find.text('13.01.2027 · 5/36'), findsOneWidget);
      expect(find.text('Yaklaşan ödeme'), findsOneWidget);
      expect(find.text('Sonraki ödeme'), findsOneWidget);
      for (var page = 1; page < 8; page++) {
        await tester.ensureVisible(find.byTooltip('Sonraki 5 senet'));
        await tester.tap(find.byTooltip('Sonraki 5 senet'));
        await tester.pump();
      }
      expect(rows(), findsOneWidget);
      expect(find.text('13.08.2029 · 36/36'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
