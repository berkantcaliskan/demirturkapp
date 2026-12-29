import '../../services/user_facing_error.dart';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../services/live_feed.dart';
import '../../services/portal_repository.dart';
import '../../widgets/website_blurred_background.dart';
import '../chat/conversation_page.dart';

class AdminSupportInboxScreen extends StatefulWidget {
  const AdminSupportInboxScreen({
    super.key,
    required this.repository,
    this.closedOnly = false,
    this.initialTicketId,
  });

  final PortalRepository repository;
  final bool closedOnly;
  final String? initialTicketId;

  @override
  State<AdminSupportInboxScreen> createState() =>
      _AdminSupportInboxScreenState();
}

class _AdminSupportInboxScreenState extends State<AdminSupportInboxScreen> {
  List<Map<String, dynamic>> _allTickets = const [];
  bool _loading = true;
  Object? _error;
  bool _initialTicketOpened = false;
  late final LiveFeed<List<Map<String, dynamic>>> _feed;

  /// Opening the contact page already creates a chat, so one without messages
  /// means the customer has not written anything.
  List<Map<String, dynamic>> get _tickets => _allTickets
      .where(
        (row) =>
            (row['closed_at'] != null) == widget.closedOnly &&
            (row['ticket_messages'] as List? ?? const []).isNotEmpty,
      )
      .toList();

  @override
  void initState() {
    super.initState();
    _feed = LiveFeed(
      load: widget.repository.loadMyTickets,
      watch: widget.repository.watchMyTickets,
      onData: _show,
      onError: (error) => setState(() {
        _loading = false;
        _error = error;
      }),
    )..start();
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  void _show(List<Map<String, dynamic>> rows) {
    setState(() {
      _allTickets = rows;
      _loading = false;
      _error = null;
    });
    if (_initialTicketOpened || widget.initialTicketId == null) return;
    _initialTicketOpened = true;
    final ticket = rows
        .where((row) => row['id'] == widget.initialTicketId)
        .firstOrNull;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ticket != null) {
        unawaited(_openConversation(ticket));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bu sohbet müşteri tarafından silinmiş.')),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tickets = _tickets;
    final title = widget.closedOnly ? 'Kapanan Sohbetler' : 'Müşteri Mesajları';
    return RefreshIndicator(
      onRefresh: _feed.refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppGlass.textPrimary(context),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.closedOnly
                ? 'Müşterinin bitirdiği şirket sohbetleri tarih sırasıyla saklanır.'
                : 'Müşterilerden gelen ve açık kalan konuşmalar.',
            style: const TextStyle(color: Color(0xFFA9A39A), fontSize: 12),
          ),
          const SizedBox(height: 14),
          if (_error != null)
            Text(
              userFacingError(_error, fallback: 'Yüklenemedi. Tekrar deneyin.'),
              style: const TextStyle(color: Color(0xFFE11D48)),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          if (!_loading && _error == null && tickets.isEmpty)
            _emptyState(
              context,
              widget.closedOnly
                  ? 'Kapanmış sohbet yok.'
                  : 'Açık müşteri sohbeti yok.',
            ),
          ...tickets.map((ticket) => _ticketTile(context, ticket)),
        ],
      ),
    );
  }

  (String, IconData, Color) _channel(Map<String, dynamic> ticket) =>
      switch (ticket['channel']) {
        'advisor' => (
          'Satış danışmanı',
          CupertinoIcons.person_fill,
          const Color(0xFFE11D48),
        ),
        'finance' => (
          'Muhasebe',
          CupertinoIcons.creditcard_fill,
          const Color(0xFF10B981),
        ),
        _ => (
          'Genel sohbet',
          CupertinoIcons.chat_bubble_2_fill,
          const Color(0xFFFF9F0A),
        ),
      };

  String _ticketLabel(Map<String, dynamic> ticket) {
    final channel = _channel(ticket).$1;
    final contract = (ticket['customer'] as Map?)?['contract_number'];
    return contract == null ? channel : '$channel • $contract';
  }

  Widget _ticketTile(BuildContext context, Map<String, dynamic> ticket) {
    final customer = ticket['customer'] as Map<String, dynamic>? ?? const {};
    final messages = ticket['ticket_messages'] as List? ?? const [];
    final lastMessage = messages.isEmpty
        ? null
        : messages.last as Map<String, dynamic>;
    final (channel, icon, color) = _channel(ticket);
    final contract = customer['contract_number'];
    final dateValue = ticket[widget.closedOnly ? 'closed_at' : 'updated_at']
        ?.toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        borderRadius: 18,
        padding: EdgeInsets.zero,
        child: CupertinoButton(
          padding: const EdgeInsets.all(14),
          onPressed: () => _openConversation(ticket),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .15),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 17),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customer['full_name']?.toString() ?? 'Müşteri',
                      style: TextStyle(
                        color: AppGlass.textPrimary(context),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 7,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: .15),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            channel,
                            style: TextStyle(
                              color: AppGlass.textPrimary(context),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (contract != null)
                          Text(
                            contract.toString(),
                            style: const TextStyle(
                              color: Color(0xFFA9A39A),
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                    if (lastMessage != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        lastMessage['body']?.toString() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFCDC8C0),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (dateValue != null)
                    Text(
                      dateValue.substring(0, 10),
                      style: const TextStyle(
                        color: Color(0xFF8D877F),
                        fontSize: 10,
                      ),
                    ),
                  const SizedBox(height: 4),
                  const Icon(
                    CupertinoIcons.chevron_right,
                    color: Color(0xFF9C958C),
                    size: 14,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openConversation(Map<String, dynamic> ticket) async {
    final customer = ticket['customer'] as Map<String, dynamic>? ?? const {};
    await Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => ConversationPage(
          repository: widget.repository,
          ticketId: ticket['id'].toString(),
          title: customer['full_name']?.toString() ?? 'Müşteri',
          subtitle: _ticketLabel(ticket),
          staffView: true,
          readOnlyNote: ticket['closed_at'] != null
              ? 'Bu sohbet müşteri tarafından kapatıldı. Arşiv kaydı saklanıyor.'
              : null,
        ),
      ),
    );
    if (mounted) unawaited(_feed.refresh());
  }

  Widget _emptyState(BuildContext context, String label) => Padding(
    padding: const EdgeInsets.only(top: 40),
    child: Center(
      child: Text(
        label,
        style: const TextStyle(color: Color(0xFFA9A39A), fontSize: 13),
      ),
    ),
  );
}
