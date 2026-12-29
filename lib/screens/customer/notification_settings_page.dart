import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/portal_repository.dart';
import '../../widgets/settings_page.dart';
import '../../widgets/website_blurred_background.dart';

/// Which notifications reach this customer's phone. The server reads the same
/// keys before it sends a push; one that was never set counts as on.
class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({
    super.key,
    required this.repository,
    required this.onPhonePermission,
  });

  final PortalRepository? repository;
  final VoidCallback onPhonePermission;

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

const _groups = {
  'Mesajlar': {
    'notify_message_advisor': 'Satış danışmanımdan gelen mesajlar',
    'notify_message_finance': 'Muhasebe departmanından gelen mesajlar',
    'notify_message_general': 'Hızlı iletişimden gelen mesajlar',
  },
  'Ödemeler': {
    'notify_payment_reminder': 'Yaklaşan ödeme hatırlatmaları',
    'notify_payment_overdue': 'Geciken ödeme uyarıları',
    'notify_payment_receipt': 'Dekont ve ödeme onayı bildirimleri',
  },
};

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  Map<String, dynamic>? _settings;
  bool _failed = false;
  final _saving = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final repository = widget.repository;
    if (repository == null) return;
    setState(() => _failed = false);
    try {
      final settings = await repository.loadUserPreferences().timeout(
        const Duration(seconds: 20),
      );
      if (mounted) setState(() => _settings = {...settings});
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _set(String key, bool value) async {
    setState(() {
      _settings![key] = value;
      _saving.add(key);
    });
    try {
      await widget.repository!
          .saveUserPreferences({key: value})
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      if (!mounted) return;
      setState(() => _settings![key] = !value);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bildirim ayarı kaydedilemedi. Tekrar deneyin.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12.5, color: AppGlass.textMuted(context));
    final settings = _settings;
    return SettingsPage(
      title: 'Bildirimler',
      children: [
        if (widget.repository == null)
          Text('Bildirim ayarları için oturum açın.', style: muted)
        else if (_failed)
          Center(
            child: Column(
              children: [
                Text('Bildirim ayarları yüklenemedi.', style: muted),
                TextButton(onPressed: _load, child: const Text('Tekrar dene')),
              ],
            ),
          )
        else if (settings == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else ...[
          for (final MapEntry(key: title, value: rows) in _groups.entries) ...[
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 10),
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppGlass.textPrimary(context),
                ),
              ),
            ),
            SettingsGroup(
              children: [
                for (final MapEntry(:key, value: label) in rows.entries)
                  SwitchListTile.adaptive(
                    title: Text(label),
                    value: settings[key] != false,
                    activeThumbColor: Colors.white,
                    activeTrackColor: const Color(0xFFE11D48),
                    onChanged: _saving.contains(key)
                        ? null
                        : (value) => unawaited(_set(key, value)),
                  ),
              ],
            ),
            const SizedBox(height: 22),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Kapattığınız bildirimler telefonunuza gelmez. Uygulamadaki '
              'zilde görünmeye devam eder.',
              style: muted,
            ),
          ),
          const SizedBox(height: 22),
          SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.phonelink_ring_outlined,
                title: 'Telefon bildirim izni',
                subtitle: 'Hiç bildirim gelmiyorsa dokunun.',
                onTap: widget.onPhonePermission,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
