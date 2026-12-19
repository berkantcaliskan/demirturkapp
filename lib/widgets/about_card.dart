import 'package:flutter/material.dart';

import '../models/app_release.dart';
import 'settings_page.dart';
import 'website_blurred_background.dart';

class AboutTile extends StatelessWidget {
  const AboutTile({super.key, this.showHistory = false});

  final bool showHistory;

  @override
  Widget build(BuildContext context) => SettingsRow(
    icon: Icons.info_outline,
    title: 'Hakkında',
    opensPage: true,
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AboutPage(showHistory: showHistory),
      ),
    ),
  );
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, this.showHistory = false});

  final bool showHistory;

  @override
  Widget build(BuildContext context) {
    final current = appReleases.first;
    return SettingsPage(
      title: 'Hakkında',
      children: [
        const SizedBox(height: 8),
        Image.asset(
          AppGlass.isDark(context)
              ? 'assets/images/demirturk-emblem-white.png'
              : 'assets/images/demirturk-emblem-dark.png',
          height: 72,
          excludeFromSemantics: true,
        ),
        const SizedBox(height: 14),
        Text(
          'Demirtürk Mobil',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: AppGlass.textPrimary(context),
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Sürüm ${current.version}',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppGlass.textMuted(context), fontSize: 13),
        ),
        const SizedBox(height: 24),
        GlassCard(
          padding: const EdgeInsets.all(20),
          child: _ReleaseNotes(
            heading: 'Bu sürümdeki yenilikler',
            release: current,
          ),
        ),
        if (showHistory) ...[
          const SizedBox(height: 14),
          GlassCard(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ExpansionTile(
              leading: const Icon(Icons.history),
              title: const Text('Geçmiş sürümler'),
              shape: const Border(),
              collapsedShape: const Border(),
              childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final release in appReleases.skip(1))
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _ReleaseNotes(
                      heading: 'Sürüm ${release.version}',
                      release: release,
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        const _Copyright(),
      ],
    );
  }
}

/// Small emblem, app name and the copyright line below the notes.
class _Copyright extends StatelessWidget {
  const _Copyright();

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 4,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            AppGlass.isDark(context)
                ? 'assets/images/demirturk-emblem-white.png'
                : 'assets/images/demirturk-emblem-dark.png',
            height: 12,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: 6),
          Text(
            'Demirtürk Mobil',
            style: TextStyle(
              color: AppGlass.textSecondary(context),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      Text(
        '© 2026 Tüm hakları saklıdır.',
        style: TextStyle(color: AppGlass.textMuted(context), fontSize: 11),
      ),
    ],
  );
}

class _ReleaseNotes extends StatelessWidget {
  const _ReleaseNotes({required this.heading, required this.release});

  final String heading;
  final AppRelease release;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        heading,
        style: TextStyle(
          color: AppGlass.textPrimary(context),
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        release.date,
        style: TextStyle(color: AppGlass.textMuted(context), fontSize: 12),
      ),
      for (final note in release.notes)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '• $note',
            style: TextStyle(
              color: AppGlass.textSecondary(context),
              fontSize: 13,
              height: 1.35,
            ),
          ),
        ),
    ],
  );
}
