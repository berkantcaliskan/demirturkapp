import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/portal_repository.dart';
import '../chat/conversation_page.dart';

class DelegatedConversationsScreen extends StatefulWidget {
  const DelegatedConversationsScreen({
    super.key,
    required this.repository,
    required this.accountId,
  });

  final PortalRepository repository;
  final String accountId;

  @override
  State<DelegatedConversationsScreen> createState() =>
      _DelegatedConversationsScreenState();
}

class _DelegatedConversationsScreenState
    extends State<DelegatedConversationsScreen> {
  late Future<List<Map<String, dynamic>>> _tickets = widget.repository
      .listDelegatedTickets(widget.accountId);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    appBar: AppBar(title: const Text('Hesabın sohbetleri')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _tickets,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(
                () => _tickets = widget.repository.listDelegatedTickets(
                  widget.accountId,
                ),
              ),
              child: const Text('Sohbetleri yeniden yükle'),
            ),
          );
        }
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        final tickets = snapshot.data!;
        if (tickets.isEmpty)
          return const Center(child: Text('Bu hesabın sohbeti yok.'));
        return ListView.builder(
          itemCount: tickets.length,
          itemBuilder: (context, index) {
            final ticket = tickets[index];
            return ListTile(
              title: Text(ticket['subject'].toString()),
              subtitle: Text(
                [
                  ticket['customer_name'],
                  if (ticket['closed_at'] != null) 'Kapalı',
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ConversationPage(
                    repository: widget.repository,
                    ticketId: ticket['id'].toString(),
                    title: ticket['customer_name']?.toString() ?? 'Müşteri',
                    subtitle: 'Seçilen hesap adına yazıyorsunuz',
                    staffView: true,
                    readerId: widget.accountId,
                    readOnlyNote: ticket['closed_at'] == null
                        ? null
                        : 'Bu sohbet kapalı.',
                    onSendText: (text) =>
                        widget.repository.performPortalAccountAction(
                          widget.accountId,
                          'send_message',
                          {'ticket_id': ticket['id'].toString(), 'body': text},
                        ),
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class DelegatedPaymentsScreen extends StatefulWidget {
  const DelegatedPaymentsScreen({
    super.key,
    required this.repository,
    required this.accountId,
  });

  final PortalRepository repository;
  final String accountId;

  @override
  State<DelegatedPaymentsScreen> createState() =>
      _DelegatedPaymentsScreenState();
}

class _DelegatedPaymentsScreenState extends State<DelegatedPaymentsScreen> {
  late Future<List<Map<String, dynamic>>> _payments = widget.repository
      .loadPendingPaymentReviews();
  bool _reviewing = false;

  Future<void> _openReceipt(String path) async {
    try {
      final url = await widget.repository.getPaymentReceiptUrl(path);
      if (!mounted) return;
      if (!await launchUrl(url, mode: LaunchMode.externalApplication))
        throw StateError('No receipt viewer');
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Dekont açılamadı.')));
    }
  }

  Future<void> _review(String submissionId) async {
    if (_reviewing) return;
    String reason = '';
    final decision = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bu hesap adına dekontu incele'),
        content: TextField(
          decoration: const InputDecoration(labelText: 'Ret gerekçesi'),
          onChanged: (value) => reason = value.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'rejected'),
            child: const Text('Reddet'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'approved'),
            child: const Text('Onayla'),
          ),
        ],
      ),
    );
    if (decision == null || !mounted) return;
    setState(() => _reviewing = true);
    try {
      await widget.repository.performPortalAccountAction(
        widget.accountId,
        'review_payment',
        {'submission_id': submissionId, 'decision': decision, 'reason': reason},
      );
      if (mounted)
        setState(
          () => _payments = widget.repository.loadPendingPaymentReviews(),
        );
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Karar kaydedilemedi. Dekont daha önce incelenmiş olabilir.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _reviewing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    appBar: AppBar(title: const Text('Bekleyen dekontlar')),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _payments,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(
                () => _payments = widget.repository.loadPendingPaymentReviews(),
              ),
              child: const Text('Dekontları yeniden yükle'),
            ),
          );
        }
        if (!snapshot.hasData)
          return const Center(child: CircularProgressIndicator());
        final payments = snapshot.data!;
        if (payments.isEmpty)
          return const Center(child: Text('İncelenmeyi bekleyen dekont yok.'));
        return ListView.builder(
          itemCount: payments.length,
          itemBuilder: (context, index) {
            final payment = payments[index];
            final customer = payment['customers'] as Map?;
            final note = payment['promissory_notes'] as Map?;
            final receiptPath = payment['receipt_object_path'] as String?;
            return Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    title: Text(
                      customer?['full_name']?.toString() ?? 'Müşteri',
                    ),
                    subtitle: Text(note?['note_number']?.toString() ?? ''),
                  ),
                  Wrap(
                    children: [
                      if (receiptPath != null)
                        TextButton(
                          onPressed: () => _openReceipt(receiptPath),
                          child: const Text('Dekontu aç'),
                        ),
                      if (note?['crm_plan_id'] != null)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 14,
                          ),
                          child: Text('Bu dekont e-Demirtürk’te onaylanır.'),
                        )
                      else
                        TextButton(
                          onPressed: _reviewing
                              ? null
                              : () => _review(payment['id'].toString()),
                          child: const Text('İncele'),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    ),
  );
}
