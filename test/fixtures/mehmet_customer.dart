import 'package:senet_takip/services/app_state.dart';

AppState demoFixture() => AppState()
  ..replaceBackendCustomerData(
    customerRow: {
      'id': 'example',
      'full_name': 'Mehmet Yılmaz',
      'phone': '',
      'contract_number': 'YS3-2026-001',
      'contract_status': 'approved',
      'project_name': 'Yenişehir 3',
      'unit_label': 'A Blok · Daire 12 · 2+1',
      'project_status': 'Teslimat yaklaşıyor',
      'down_payment_amount': 1500000,
      'is_demo': true,
      'assigned_advisor_name': 'Ertuğrul',
    },
    noteRows: [
      for (var i = 1; i <= 36; i++)
        {
          'id': 'note-$i',
          'customer_id': 'example',
          'note_number': 'YS3-2026-${i.toString().padLeft(3, '0')}',
          'installment_index': i,
          'total_installments': 36,
          'amount': i <= 30
              ? 35000
              : i <= 35
              ? 116666.67
              : 116666.65,
          'status': i <= 3 ? 'paid' : 'pending',
          'due_date': DateTime(2026, 9 + i - 1, 13).toIso8601String(),
        },
    ],
    bankRows: [],
  );
