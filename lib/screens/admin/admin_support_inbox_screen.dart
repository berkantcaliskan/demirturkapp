import '../../services/user_facing_error.dart';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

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
  List<Map<String, dynamic>> _tickets = const [];
  bool _loading = true;
  Object? _error;
  bool _initialTicketOpened = false;
  StreamSubscription<List<Map<String, dynamic>>>? _ticketSubscription;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _ticketSubscription = widget.repository.watchMyTickets().listen((_) {
      unawaited(_load());
    });
  }

  @override
  void dispose() {
    _ticketSubscription?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.repository.loadMyTickets();
      if (!mounted) return;
      setState(() {
        _tickets = rows
            .where((row) => (row['closed_at'] != null) == widget.closedOnly)
            .toList();
        _loading = false;
        _error = null;
      });
      if (!_initialTicketOpened && widget.initialTicketId != null) {
        _initialTicketOpened = true;
        final ticket = _tickets
            .where((row) => row['id'] == widget.initialTicketId)
            .firstOrNull;
        if (ticket != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) unawaited(_openConversation(ticket));
          });
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.closedOnly ? 'Kapanan Sohbetler' : 'Müşteri Mesajları';
    return RefreshIndicator(
      onRefresh: _load,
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
          if (!_loading && _tickets.isEmpty)
            _emptyState(
              context,
              widget.closedOnly
                  ? 'Kapanmış sohbet yok.'
                  : 'Açık müşteri sohbeti yok.',
            ),
          ..._tickets.map((ticket) => _ticketTile(context, ticket)),
        ],
      ),
    );
  }

  String _ticketLabel(Map<String, dynamic> ticket) {
    final channel = switch (ticket['channel']) {
      'advisor' => 'Satış danışmanı',
      'finance' => 'Muhasebe',
      _ => 'Genel sohbet',
    };
    final contract = (ticket['customer'] as Map?)?['contract_number'];
    return contract == null ? channel : '$channel • $contract';
  }

  Widget _ticketTile(BuildContext context, Map<String, dynamic> ticket) {
    final customer = ticket['customer'] as Map<String, dynamic>? ?? const {};
    final messages = ticket['ticket_messages'] as List? ?? const [];
    final lastMessage = messages.isEmpty
        ? null
        : messages.last as Map<String, dynamic>;
    final isQuick = ticket['is_quick_conversation'] == true;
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
                  color:
                      (isQuick
                              ? const Color(0xFFFF9F0A)
                              : const Color(0xFFE11D48))
                          .withValues(alpha: .15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isQuick
                      ? CupertinoIcons.bolt_horizontal_circle_fill
                      : CupertinoIcons.chat_bubble_2_fill,
                  color: isQuick ? Color(0xFFFF9F0A) : Color(0xFFE11D48),
                  size: 17,
                ),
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
                    const SizedBox(height: 2),
                    Text(
                      _ticketLabel(ticket),
                      style: const TextStyle(
                        color: Color(0xFFA9A39A),
                        fontSize: 11,
                      ),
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
          readOnlyNote: widget.closedOnly
              ? 'Bu sohbet müşteri tarafından kapatıldı. Arşiv kaydı saklanıyor.'
              : null,
        ),
      ),
    );
    if (mounted) unawaited(_load());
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
