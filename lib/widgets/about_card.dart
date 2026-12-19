import 'package:flutter/material.dart';

import '../models/app_release.dart';
import 'website_blurred_background.dart';

class AboutCard extends StatelessWidget {
  const AboutCard({super.key, this.showHistory = false});

  final bool showHistory;

  @override
  Widget build(BuildContext context) {
    final current = appReleases.first;
    final title = TextStyle(
      color: AppGlass.textPrimary(context),
      fontWeight: FontWeight.w700,
      fontSize: 14,
    );
    return GlassCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text('Hakkında', style: title),
            subtitle: Text('Demirtürk Mobil · Sürüm ${current.version}'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: _ReleaseNotes(
              heading: 'Bu sürümdeki yenilikler',
              release: current,
            ),
          ),
          if (showHistory)
            ExpansionTile(
              leading: const Icon(Icons.history),
              title: Text('Geçmiş sürümler', style: title),
              shape: const Border(),
              collapsedShape: const Border(),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final release in appReleases.skip(1))
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _ReleaseNotes(
                      heading: 'Sürüm ${release.version}',
                      release: release,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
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
