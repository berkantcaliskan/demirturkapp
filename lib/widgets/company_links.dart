import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_select.dart';
import 'brand_icon.dart';
import 'pill_shape.dart';
import 'website_blurred_background.dart';

class CompanyLink {
  const CompanyLink(this.label, this.url, this.icon, [this.mark]);

  final String label;
  final String url;
  final IconData icon;

  /// Brand logo shown instead of [icon].
  final BrandMark? mark;

  Widget image(Color color, double size) => mark == null
      ? Icon(icon, size: size, color: color)
      : BrandIcon(mark!, size: size, color: color);
}

const companyPhone = CompanyLink(
  '0 (531) 373 00 54',
  'tel:+905313730054',
  Icons.phone_outlined,
);
const companyEmail = CompanyLink(
  'iletisim@demirturkinsaat.com',
  'mailto:iletisim@demirturkinsaat.com',
  Icons.mail_outline,
);
const companyOffice = CompanyLink(
  'Aziziye Mahallesi, Doğu Karadeniz Caddesi, Ata Sahil Sitesi No. 1, Karasu / Sakarya',
  'https://www.google.com/maps/search/?api=1&query=$_officeQuery',
  Icons.location_on_outlined,
);
const _officeQuery =
    'Aziziye%20Mahallesi%20Do%C4%9Fu%20Karadeniz%20Caddesi%20Ata%20Sahil%20Sitesi%20No%201%20Karasu%20Sakarya';

/// Map apps offered for the office address. The web addresses open the app
/// when it is installed and the browser otherwise.
List<AppMenuOption<String>> _mapOptions() => [
  if (defaultTargetPlatform != TargetPlatform.android)
    const AppMenuOption(
      'https://maps.apple.com/?q=$_officeQuery',
      'Apple Haritalar',
    ),
  AppMenuOption(companyOffice.url, 'Google Haritalar'),
  const AppMenuOption(
    'https://yandex.com/maps/?text=$_officeQuery',
    'Yandex Haritalar',
  ),
  // Android lists the other installed map apps itself.
  if (defaultTargetPlatform == TargetPlatform.android)
    const AppMenuOption('geo:0,0?q=$_officeQuery', 'Diğer harita uygulamaları'),
];
const companyPrivacy = CompanyLink(
  'Gizlilik Politikası',
  'https://www.demirturkinsaat.com/gizlilik-politikasi-20122026',
  Icons.privacy_tip_outlined,
);
const _website = CompanyLink(
  'Web sitesi',
  'https://www.demirturkinsaat.com/',
  Icons.language,
);
const _socialLinks = [
  CompanyLink(
    'Instagram',
    'https://www.instagram.com/demirturkinsaat/',
    Icons.photo_camera_outlined,
    BrandMark.instagram,
  ),
  CompanyLink(
    'YouTube',
    'https://www.youtube.com/@demirturkinsaatkarasu',
    Icons.smart_display_outlined,
    BrandMark.youtube,
  ),
  CompanyLink(
    'TikTok',
    'https://www.tiktok.com/@demirturkinsaat',
    Icons.music_note_outlined,
    BrandMark.tiktok,
  ),
];
const _sahibindenLinks = [
  CompanyLink(
    'Sahibinden',
    'https://demirturkyapinsaat.sahibinden.com/',
    Icons.storefront_outlined,
    BrandMark.sahibinden,
  ),
  CompanyLink(
    'Sahibinden 2',
    'https://karasudemirturk.sahibinden.com/',
    Icons.storefront_outlined,
    BrandMark.sahibinden,
  ),
];
const _hepsiemlak = CompanyLink(
  'Hepsiemlak',
  'https://www.hepsiemlak.com/emlak-ofisi/demirturk-yapi-insaat-sanayi-ve-ticaret-limited-si-159946',
  Icons.apartment_outlined,
  BrandMark.hepsiemlak,
);

/// Opens [link]; the office address first asks which map app to use, in a menu
/// next to the widget that owns [context].
Future<void> openCompanyLink(BuildContext context, CompanyLink link) async {
  if (identical(link, companyOffice)) {
    final map = await showAppMenu<String>(context, options: _mapOptions());
    if (map == null || !context.mounted) return;
    link = CompanyLink(map.label, map.value, link.icon);
  }
  try {
    final uri = Uri.parse(link.url);
    final opened = await launchUrl(
      uri,
      mode: uri.scheme == 'https'
          ? LaunchMode.externalApplication
          : LaunchMode.platformDefault,
    );
    if (opened) return;
  } catch (_) {
    // Keep the current screen usable when an external app is unavailable.
  }
  if (!context.mounted) return;
  final message = switch (Uri.parse(link.url).scheme) {
    'tel' => 'Arama ekranı açılamadı. Numaramız ${link.label}.',
    'mailto' => 'E-posta uygulaması açılamadı. Adresimiz ${link.label}.',
    _ => '${link.label} açılamadı. Lütfen tekrar deneyin.',
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class CompanyLinksFooter extends StatelessWidget {
  const CompanyLinksFooter({super.key});

  Future<void> _chooseStore(BuildContext context) async {
    final selected = await showAppMenu<CompanyLink>(
      context,
      options: [
        for (final link in _sahibindenLinks) AppMenuOption(link, link.label),
      ],
    );
    if (selected != null && context.mounted) {
      await openCompanyLink(context, selected.value);
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 2,
    children: [
      for (final link in _socialLinks) _button(context, link),
      Builder(
        builder: (context) => IconButton(
          tooltip: 'Sahibinden mağazalarımız',
          onPressed: () => _chooseStore(context),
          icon: _sahibindenLinks.first.image(
            AppGlass.textSecondary(context),
            21,
          ),
        ),
      ),
      _button(context, _hepsiemlak),
      _button(context, companyPhone),
      _button(context, companyEmail),
    ],
  );

  Widget _button(BuildContext context, CompanyLink link) => IconButton(
    tooltip: link.label,
    onPressed: () => openCompanyLink(context, link),
    icon: link.image(AppGlass.textSecondary(context), 21),
  );
}

/// Website, social accounts, e-mail and the listing sites, four to a row.
class CompanyLinksCard extends StatelessWidget {
  const CompanyLinksCard({super.key});

  @override
  Widget build(BuildContext context) {
    final links = [
      for (final link in [_website, ..._socialLinks]) (link, link.label),
      (companyEmail, 'E-posta'),
      for (final link in [_hepsiemlak, ..._sahibindenLinks]) (link, link.label),
    ];
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 18, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'Demirtürk bağlantıları',
              style: TextStyle(
                color: AppGlass.textPrimary(context),
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          const SizedBox(height: 10),
          for (var row = 0; row < links.length; row += 4)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Empty cells keep the last row on the same columns.
                for (var i = row; i < row + 4; i++)
                  Expanded(
                    child: i < links.length
                        ? _LinkButton(link: links[i].$1, label: links[i].$2)
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _LinkButton extends StatelessWidget {
  const _LinkButton({required this.link, required this.label});

  final CompanyLink link;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      customBorder: const Pill75Border(),
      onTap: () => openCompanyLink(context, link),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Column(
          children: [
            if (identical(link, _website))
              // Our emblem in one colour, like the other logos.
              Image.asset(
                'assets/images/demirturk-emblem-white.png',
                width: 28,
                height: 24,
                fit: BoxFit.contain,
                color: AppGlass.textPrimary(context),
              )
            else
              link.image(AppGlass.textPrimary(context), 24),
            const SizedBox(height: 8),
            // Same height for every label, so one that is scaled down to fit
            // stays on the line of its neighbours.
            SizedBox(
              height: MediaQuery.textScalerOf(context).scale(11.5) * 1.4,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    color: AppGlass.textSecondary(context),
                    fontSize: 11.5,
                    height: 1.25,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class CompanyContactCard extends StatelessWidget {
  const CompanyContactCard({super.key});

  @override
  Widget build(BuildContext context) => const GlassCard(
    padding: EdgeInsets.symmetric(vertical: 8),
    child: Column(
      children: [
        _CompanyLinkTile(link: companyPhone, bold: true),
        _CompanyLinkTile(link: companyEmail),
        _CompanyLinkTile(link: companyOffice),
      ],
    ),
  );
}

class CompanyPhoneCard extends StatelessWidget {
  const CompanyPhoneCard({super.key});

  @override
  Widget build(BuildContext context) => const GlassCard(
    padding: EdgeInsets.symmetric(vertical: 8),
    child: _CompanyLinkTile(link: companyPhone, bold: true),
  );
}

class _CompanyLinkTile extends StatelessWidget {
  const _CompanyLinkTile({required this.link, this.bold = false});

  final CompanyLink link;
  final bool bold;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(link.icon, color: AppGlass.textSecondary(context)),
    title: Text(
      link.label,
      style: TextStyle(
        color: AppGlass.textPrimary(context),
        fontSize: bold ? 16 : 13,
        fontWeight: bold ? FontWeight.w700 : null,
      ),
    ),
    trailing: Icon(
      Icons.chevron_right,
      color: AppGlass.textMuted(context),
      size: 18,
    ),
    onTap: () => openCompanyLink(context, link),
  );
}
