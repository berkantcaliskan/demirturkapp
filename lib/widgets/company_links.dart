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
  '444 6 954',
  'tel:4446954',
  Icons.phone_outlined,
);
const companyEmail = CompanyLink(
  'iletisim@demirturkinsaat.com',
  'mailto:iletisim@demirturkinsaat.com',
  Icons.mail_outline,
);
const companyOffice = CompanyLink(
  'Aziziye Mahallesi, Doğu Karadeniz Caddesi, Ata Sahil Sitesi No. 1, Karasu / Sakarya',
  'https://www.google.com/maps/search/?api=1&query=Aziziye+Mahallesi+Do%C4%9Fu+Karadeniz+Caddesi+Ata+Sahil+Sitesi+No+1+Karasu+Sakarya',
  Icons.location_on_outlined,
);
const companyPrivacy = CompanyLink(
  'Gizlilik Politikası',
  'https://www.demirturkinsaat.com/gizlilik-politikasi-20122026',
  Icons.privacy_tip_outlined,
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
    'Sahibinden 1',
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

Future<void> openCompanyLink(BuildContext context, CompanyLink link) async {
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

/// Social accounts and e-mail, with the listing sites behind "show more".
class CompanyLinksCard extends StatefulWidget {
  const CompanyLinksCard({super.key});

  @override
  State<CompanyLinksCard> createState() => _CompanyLinksCardState();
}

class _CompanyLinksCardState extends State<CompanyLinksCard> {
  bool _more = false;

  Widget _row(List<(CompanyLink, String)> links) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (link, label) in links)
        Expanded(
          child: _LinkButton(link: link, label: label),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => GlassCard(
    padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
    child: Column(
      children: [
        Text(
          'Demirtürk bağlantıları',
          style: TextStyle(
            color: AppGlass.textPrimary(context),
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 12),
        _row([
          for (final link in _socialLinks) (link, link.label),
          (companyEmail, 'E-posta'),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _more
              ? Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: _row([
                    for (final link in [..._sahibindenLinks, _hepsiemlak])
                      (link, link.label),
                  ]),
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: () => setState(() => _more = !_more),
          style: TextButton.styleFrom(
            foregroundColor: AppGlass.textSecondary(context),
            textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_more ? 'Daha az göster' : 'Daha fazlasını gör'),
              AnimatedRotation(
                turns: _more ? .5 : 0,
                duration: const Duration(milliseconds: 200),
                child: const Icon(Icons.keyboard_arrow_down, size: 20),
              ),
            ],
          ),
        ),
      ],
    ),
  );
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
            link.image(AppGlass.textPrimary(context), 24),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  color: AppGlass.textSecondary(context),
                  fontSize: 11.5,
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
