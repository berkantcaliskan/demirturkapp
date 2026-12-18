import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/portal_repository.dart';
import '../services/user_facing_error.dart';
import 'website_blurred_background.dart';

/// Shown to a customer whose e-Demirtürk record waits for the account's phone
/// number but was not linked at sign-up. Linking also needs the T.C. kimlik /
/// vergi numarası, because registration has no SMS check.
class CrmContractClaimCard extends StatefulWidget {
  const CrmContractClaimCard({
    super.key,
    required this.repository,
    required this.onLinked,
  });

  final PortalRepository repository;
  final Future<void> Function() onLinked;

  @override
  State<CrmContractClaimCard> createState() => _CrmContractClaimCardState();
}

class _CrmContractClaimCardState extends State<CrmContractClaimCard> {
  final _nationalId = TextEditingController();
  CrmClaimStatus _status = CrmClaimStatus.none;
  bool _busy = false;
  String? _error;

  static const notMatchedText =
      'Bilgiler eşleşmedi. T.C. kimlik veya vergi numaranızı kontrol edip tekrar deneyin.';
  static const lockedText =
      'Çok fazla deneme yapıldı. Yarın tekrar deneyebilir veya bizimle iletişime geçebilirsiniz.';
  static const reviewText =
      'Kaydınızı bulduk. Muhasebe ekibimiz kontrol edip bilgilerinizi hesabınıza ekleyecek.';

  @override
  void initState() {
    super.initState();
    _nationalId.addListener(() => setState(() {}));
    _loadStatus();
  }

  @override
  void dispose() {
    _nationalId.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    try {
      final status = await widget.repository.loadCrmClaimStatus();
      if (mounted) setState(() => _status = status);
    } catch (_) {
      // The card is optional; the pending-contract banner stays visible.
    }
  }

  bool get _valid => RegExp(r'^\d{10,11}$').hasMatch(_nationalId.text);

  Future<void> _claim() async {
    if (_busy || !_valid) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.repository.claimCrmContract(_nationalId.text);
      if (!mounted) return;
      switch (result) {
        case 'linked':
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Bilgileriniz hesabınıza geldi.')),
          );
          setState(() => _status = CrmClaimStatus.none);
          await widget.onLinked();
        case 'locked':
          setState(
            () => _status = const CrmClaimStatus(
              claimable: false,
              locked: true,
              review: false,
            ),
          );
        case 'review':
          setState(
            () => _status = const CrmClaimStatus(
              claimable: false,
              locked: false,
              review: true,
            ),
          );
        default:
          setState(() => _error = notMatchedText);
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = userFacingError(
            error,
            fallback:
                'Bilgileriniz alınamadı. Bağlantınızı kontrol edip tekrar deneyin.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_status.visible) return const SizedBox.shrink();
    final accent = AppGlass.accentBlue(context);
    final secondary = TextStyle(
      color: AppGlass.textSecondary(context),
      fontSize: 12.5,
      height: 1.45,
    );
    return GlassCard(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      padding: const EdgeInsets.all(16),
      borderRadius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.link, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Kaydınız hazır',
                  style: TextStyle(
                    color: AppGlass.textPrimary(context),
                    fontWeight: FontWeight.w700,
                    fontSize: 15.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_status.locked)
            Text(lockedText, style: secondary)
          else if (_status.review)
            Text(reviewText, style: secondary)
          else ...[
            Text(
              'Telefon numaranıza ait müşteri kaydını bulduk. Sözleşmenizi ve ödemelerinizi görmek için T.C. kimlik veya vergi numaranızı girin.',
              style: secondary,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('crm-claim-national-id'),
              controller: _nationalId,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              decoration: InputDecoration(
                labelText: 'T.C. kimlik / vergi no',
                helperText: '10 veya 11 haneli numara',
                prefixIcon: Icon(CupertinoIcons.person_crop_square, color: accent),
                errorText: _error,
                errorMaxLines: 3,
              ),
              onSubmitted: (_) => _claim(),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _valid && !_busy ? _claim : null,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(CupertinoIcons.checkmark_seal),
                label: const Text('Bilgilerimi getir'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
