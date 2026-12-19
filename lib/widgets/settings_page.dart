import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'website_blurred_background.dart';

/// Red that stays readable on the light and dark surfaces.
Color dangerColor(BuildContext context) => AppGlass.isDark(context)
    ? const Color(0xFFFF6B81)
    : const Color(0xFFC81E3A);

/// A page opened from settings: back button, title and a scrolling body.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final color = AppGlass.textPrimary(context);
    return Scaffold(
      // Opaque, so the previous page does not show through while sliding in.
      backgroundColor: Theme.of(context).canvasColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).maybePop(),
          child: Icon(
            CupertinoIcons.back,
            color: color,
            semanticLabel: 'Geri',
          ),
        ),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: children,
        ),
      ),
    );
  }
}

/// Card of settings rows with room around the highlight of each row.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => GlassCard(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(children: children),
  );
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.danger = false,
    this.opensPage = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool danger;
  final bool opensPage;

  @override
  Widget build(BuildContext context) {
    final red = danger ? dangerColor(context) : null;
    return ListTile(
      leading: Icon(icon, color: red),
      title: Text(title, style: red == null ? null : TextStyle(color: red)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: opensPage
          ? Icon(
              Icons.chevron_right,
              size: 20,
              color: AppGlass.textMuted(context),
            )
          : null,
      onTap: onTap,
    );
  }
}

/// Red card around an action that ends the session or the account.
class DangerCard extends StatelessWidget {
  const DangerCard({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GlassCard(
    tone: GlassCardTone.urgentRed,
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: SettingsRow(icon: icon, title: title, danger: true, onTap: onTap),
  );
}

class LogoutButton extends StatelessWidget {
  const LogoutButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) =>
      DangerCard(icon: Icons.logout, title: 'Çıkış yap', onTap: onPressed);
}
