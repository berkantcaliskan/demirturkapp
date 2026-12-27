import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../models/app_models.dart';
import '../../services/app_state.dart';
import '../../services/portal_repository.dart';
import '../../widgets/website_blurred_background.dart';
import '../../widgets/customer_finance_card.dart';
import '../../widgets/customer_installment_list.dart';
import 'iban_and_statement_sheets.dart';

class CustomerNotesScreen extends StatelessWidget {
  final AppState appState;
  final PortalRepository? repository;
  final bool readOnly;

  const CustomerNotesScreen({
    super.key,
    required this.appState,
    this.repository,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final customer = appState.currentCustomer;
    final notes = appState.customerNotes
        .where((n) => n.installmentIndex > 0)
        .toList();
    final total = appState.getCustomerTotalAmount(customer.id);
    final paid = appState.getCustomerPaidAmount(customer.id);
    final remaining = appState.getCustomerRemainingAmount(customer.id);

    final paidCount = notes.where((n) => n.status == NoteStatus.paid).length;
    final remainingCount = notes.length - paidCount;

    final unpaidNotes = notes
        .where((n) => n.status != NoteStatus.paid)
        .toList();
    final nextDueNote = unpaidNotes.isNotEmpty ? unpaidNotes.first : null;

    if (customer.contractPending) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 100),
        children: [
          Text(
            'Ödemelerim',
            style: TextStyle(
              color: AppGlass.textPrimary(context),
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 14),
          GlassCard(
            borderRadius: 22,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  CupertinoIcons.doc_text_search,
                  color: Color(0xFFFF9F0A),
                ),
                const SizedBox(height: 10),
                Text(
                  'Henüz senediniz görünmüyor',
                  style: TextStyle(
                    color: AppGlass.textPrimary(context),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Senet ve ödeme bilgileriniz hesabınıza geldiğinde burada yer alacak.',
                  style: TextStyle(
                    color: AppGlass.textSecondary(context),
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
      children: [
        // 1. Üst Özet: Kalan Ödeme büyük, altında toplam miktar, kalan senet ve detaylar küçük
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'KALAN ÖDEME',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                  height: 1.1,
                  color: AppGlass.textMuted(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                formatBalanceCurrency(remaining),
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  height: 1.1,
                  color: AppGlass.textPrimary(context),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _SmallSummaryDetail(
                      label: 'Toplam',
                      value: formatCompactCurrency(total),
                    ),
                  ),
                  Expanded(
                    child: _SmallSummaryDetail(
                      label: 'Ödenen',
                      value: formatCompactCurrency(paid),
                    ),
                  ),
                  Expanded(
                    child: _SmallSummaryDetail(
                      label: 'Kalan senet',
                      value: '$remainingCount / ${notes.length}',
                    ),
                  ),
                  Expanded(
                    child: _SmallSummaryDetail(
                      label: 'Sıradaki vade',
                      value: nextDueNote != null
                          ? formatShortDate(nextDueNote.dueDate)
                          : '-',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        CustomerFinanceCard(
          appState: appState,
          customerId: customer.id,
          repository: readOnly ? null : repository,
        ),

        // 2. Şirketin banka ve IBAN bilgileri
        CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          onPressed: () => showIbanSheet(context, appState),
          child: GlassCard(
            borderRadius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppGlass.subtleSurface(context),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    CupertinoIcons.building_2_fill,
                    size: 16,
                    color: AppGlass.textPrimary(context),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    'Ödeme bilgileri',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: AppGlass.textPrimary(context),
                    ),
                  ),
                ),
                Icon(
                  CupertinoIcons.chevron_forward,
                  size: 14,
                  color: AppGlass.textSecondary(context),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 3. Tek Kart Uzun Senetler
        GlassCard(
          borderRadius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Senetler',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                      color: AppGlass.textPrimary(context),
                    ),
                  ),
                  Text(
                    '$paidCount / ${notes.length} Taksit',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: AppGlass.textMuted(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              CustomerInstallmentList(
                customer: customer,
                notes: notes,
                paginate: true,
                onNoteTap: readOnly
                    ? null
                    : (note) => showUploadReceiptSheet(
                        context,
                        appState,
                        repository: repository,
                        preselectedNote: note,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SmallSummaryDetail extends StatelessWidget {
  final String label;
  final String value;

  const _SmallSummaryDetail({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            color: AppGlass.textMuted(context),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: AppGlass.textPrimary(context),
          ),
        ),
      ],
    );
  }
}
