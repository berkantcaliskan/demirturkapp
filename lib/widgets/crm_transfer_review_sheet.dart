import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../services/portal_repository.dart';
import '../services/user_facing_error.dart';
import 'website_blurred_background.dart';

/// Finance staff: customer records that arrived from e-Demirtürk but are not linked (no app account yet, locked after failed attempts, or a
/// conflict that needs a person).
Future<void> showCrmTransferReview(
  BuildContext context, {
  required PortalRepository repository,
  Future<void> Function()? onChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) =>
      CrmTransferReviewSheet(repository: repository, onChanged: onChanged),
);

class CrmTransferReviewSheet extends StatefulWidget {
  const CrmTransferReviewSheet({
    super.key,
    required this.repository,
    this.onChanged,
  });

  final PortalRepository repository;
  final Future<void> Function()? onChanged;

  @override
  State<CrmTransferReviewSheet> createState() => _CrmTransferReviewSheetState();
}

class _CrmTransferReviewSheetState extends State<CrmTransferReviewSheet> {
  List<Map<String, dynamic>> _rows = const [];
  bool _loading = true;
  String? _error;
  String? _linkingRecordId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.loadCrmTransfers();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userFacingError(
          error,
          fallback: 'CRM aktarımları alınamadı. Tekrar deneyin.',
        );
      });
    }
  }

  Future<void> _link(
    Map<String, dynamic> transfer,
    Map<String, dynamic> candidate,
  ) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Aktarımı hesaba bağla'),
        content: Text(
          '${transfer['fullName']} adına e-Demirtürk’ten gelen kaydı '
          '${candidate['fullName']} (${candidate['phone']}) hesabına bağlamak üzeresiniz. '
          'SMS doğrulaması kullanılmadığı için kişinin kimliğini ayrıca kontrol ettiğinizi onaylayın.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Kimliği kontrol ettim, bağla'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final recordId = transfer['recordId'].toString();
    setState(() => _linkingRecordId = recordId);
    try {
      await widget.repository.linkCrmTransfer(
        recordId: recordId,
        customerId: candidate['customerId'].toString(),
      );
      if (!mounted) return;
      setState(
        () => _rows = _rows.where((row) => row['recordId'] != recordId).toList(),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kayıt hesaba bağlandı.')),
      );
      await widget.onChanged?.call();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userFacingError(
              error,
              fallback: 'Aktarım bağlanamadı. Tekrar deneyin.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _linkingRecordId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppGlass.accentBlue(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .85,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'CRM aktarımları',
                    style: TextStyle(
                      color: AppGlass.textPrimary(context),
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Listeyi yenile',
                  onPressed: _loading ? null : _load,
                  icon: Icon(CupertinoIcons.refresh, color: accent),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'e-Demirtürk’te kaydı açılan ve henüz uygulama hesabına bağlanmayan müşteriler. '
              'Müşteri aynı telefonla kaydolup kimlik, pasaport veya vergi numarasını girdiğinde kaydı kendiliğinden bağlanır.',
              style: TextStyle(
                color: AppGlass.textSecondary(context),
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    )
                  : _rows.isEmpty
                  ? const Center(child: Text('Bağlanmayı bekleyen aktarım yok.'))
                  : ListView.separated(
                      itemCount: _rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) =>
                          _buildTransfer(context, _rows[index], accent),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTransfer(
    BuildContext context,
    Map<String, dynamic> transfer,
    Color accent,
  ) {
    final candidates = (transfer['candidates'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final reason = crmTransferReasonText(transfer['reviewReason']?.toString());
    final locked = transfer['locked'] == true;
    final failed = (transfer['failedClaims'] as num?)?.toInt() ?? 0;
    final project = [
      transfer['projectName'],
      transfer['unitLabel'],
    ].where((part) => (part?.toString() ?? '').isNotEmpty).join(' · ');
    final secondary = TextStyle(
      color: AppGlass.textSecondary(context),
      fontSize: 12.5,
    );
    final busy = _linkingRecordId == transfer['recordId'];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppGlass.subtleSurface(context),
        border: Border.all(color: AppGlass.dividerColor(context)),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${transfer['fullName']} · ${transfer['phone']}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            [
              if ((transfer['contractNumber']?.toString() ?? '').isNotEmpty)
                'Sözleşme ${transfer['contractNumber']}',
              if ((transfer['nationalIdSuffix']?.toString() ?? '').isNotEmpty)
                'Kimlik son 4: ${transfer['nationalIdSuffix']}',
              if (project.isNotEmpty) project,
            ].join('\n'),
            style: secondary,
          ),
          if (locked || failed > 0 || reason != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  CupertinoIcons.exclamationmark_triangle,
                  size: 16,
                  color: accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    [
                      if (locked)
                        'Müşteri $failed kez hatalı numara girdi; otomatik bağlama 24 saat kilitli.'
                      else if (failed > 0)
                        '$failed hatalı deneme.',
                      ?reason,
                    ].join(' '),
                    style: secondary,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          if (candidates.isEmpty)
            Text(
              'Bu telefonla kayıtlı uygulama hesabı yok. Müşteri kaydolduğunda burada görünür.',
              style: secondary,
            )
          else
            for (final candidate in candidates)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(CupertinoIcons.person_crop_circle, color: accent),
                title: Text(candidate['fullName']?.toString() ?? ''),
                subtitle: Text(
                  [
                    candidate['phone'],
                    if (candidate['contractNumber'] != null)
                      'Mobil sözleşme ${candidate['contractNumber']}',
                  ].join(' · '),
                ),
                trailing: FilledButton(
                  onPressed: _linkingRecordId == null
                      ? () => _link(transfer, candidate)
                      : null,
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Bağla'),
                ),
              ),
        ],
      ),
    );
  }
}
