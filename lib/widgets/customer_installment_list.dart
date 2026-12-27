import 'package:flutter/material.dart';

import '../models/app_models.dart';
import 'website_blurred_background.dart';

/// Five records per page; every instalment remains reachable.
class CustomerInstallmentList extends StatefulWidget {
  const CustomerInstallmentList({
    super.key,
    required this.customer,
    required this.notes,
    this.paginate = true,
    this.onNoteTap,
  });
  final Customer customer;
  final List<PromissoryNote> notes;
  final bool paginate;
  final ValueChanged<PromissoryNote>? onNoteTap;
  @override
  State<CustomerInstallmentList> createState() =>
      _CustomerInstallmentListState();
}

class _CustomerInstallmentListState extends State<CustomerInstallmentList> {
  int _page = 0;
  @override
  void didUpdateWidget(covariant CustomerInstallmentList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.customer.id != widget.customer.id) _page = 0;
  }

  @override
  Widget build(BuildContext context) {
    final sorted = [...widget.notes]
      ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
    final unpaid = sorted.where((n) => n.remainingAmount > 0).toList();
    final pages = (sorted.length / 5).ceil().clamp(1, 100000);
    final page = _page.clamp(0, pages - 1);
    final visible = sorted.skip(widget.paginate ? page * 5 : 0).take(5);
    return Column(
      children: [
        for (final note in visible)
          Padding(
            key: ValueKey('installment-${note.id}'),
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: note.status == NoteStatus.paid
                  ? const Color(0xFF30D158)
                        .withValues(alpha: AppGlass.isDark(context) ? .12 : .07)
                  : AppGlass.subtleSurface(context),
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap:
                    note.status == NoteStatus.paid || widget.onNoteTap == null
                    ? null
                    : () => widget.onNoteTap!(note),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: Image.asset(
                          widget.customer.projectImageAsset,
                          width: 44,
                          height: 48,
                          cacheHeight:
                              (48 * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    widget.customer.projectTitle,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: AppGlass.textPrimary(context),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  formatCompactCurrency(note.amount),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppGlass.textPrimary(context),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${formatShortDate(note.dueDate)} · ${note.installmentIndex}/${note.totalInstallments}',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppGlass.textSecondary(context),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              note.isPartiallyPaid
                                  ? 'Kısmen ödendi'
                                  : note.status == NoteStatus.pending &&
                                        unpaid.firstOrNull?.id == note.id
                                  ? 'Yaklaşan ödeme'
                                  : note.status == NoteStatus.pending &&
                                        unpaid.skip(1).firstOrNull?.id ==
                                            note.id
                                  ? 'Sonraki ödeme'
                                  : note.status.label,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: note.status == NoteStatus.paid
                                    ? const Color(0xFF219653)
                                    : note.status == NoteStatus.overdue
                                    ? const Color(0xFFE11D48)
                                    : AppGlass.textSecondary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (widget.paginate && pages > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Önceki 5 senet',
                onPressed: page > 0
                    ? () => setState(() => _page = page - 1)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                '${page * 5 + 1}–${(page * 5 + 5).clamp(0, sorted.length)} / ${sorted.length}',
                style: TextStyle(
                  fontSize: 12,
                  color: AppGlass.textSecondary(context),
                ),
              ),
              IconButton(
                tooltip: 'Sonraki 5 senet',
                onPressed: page < pages - 1
                    ? () => setState(() => _page = page + 1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }
}
