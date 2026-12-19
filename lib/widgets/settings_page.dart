import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'pill_shape.dart';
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
    this.opensPage = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool opensPage;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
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

/// Red icon and label with no card or fill behind them.
class DangerButton extends StatelessWidget {
  const DangerButton({
    super.key,
    required this.icon,
    required this.title,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: dangerColor(context),
        shape: const Pill75Border(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
      icon: Icon(icon, size: 19),
      label: Text(title),
    ),
  );
}

class LogoutButton extends StatelessWidget {
  const LogoutButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DangerButton(
    icon: Icons.logout,
    title: 'Çıkış yap',
    onPressed: onPressed,
  );
}
