import 'package:flutter/material.dart';

import '../../services/app_state.dart';
import '../../services/portal_repository.dart';
import '../../widgets/about_card.dart';
import '../../widgets/app_select.dart';
import '../../widgets/app_text_size.dart';
import '../../widgets/company_links.dart';
import '../../widgets/settings_page.dart';
import '../../widgets/website_blurred_background.dart';
import 'customer_contract_card.dart';
import 'customer_profile_page.dart';
import 'notification_settings_page.dart';

class CustomerAccountSettings extends StatelessWidget {
  const CustomerAccountSettings({
    super.key,
    required this.state,
    required this.repository,
    required this.onLogout,
    required this.onUpdated,
    required this.onThemeChanged,
    required this.onTextSizeChanged,
    required this.onNotifications,
  });
  final AppState state;
  final PortalRepository? repository;
  final VoidCallback onLogout;
  final Future<void> Function() onUpdated;
  final Future<void> Function(ThemeMode) onThemeChanged;
  final Future<void> Function(AppTextSize) onTextSizeChanged;
  final VoidCallback onNotifications;

  Widget _heading(BuildContext context, String text, [double size = 18]) =>
      Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Text(
          text,
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w700,
            color: AppGlass.textPrimary(context),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
    children: [
      _heading(context, 'Hesap ayarları', 22),
      const SizedBox(height: 18),
      SettingsGroup(
        children: [
          SettingsRow(
            icon: Icons.person_outline,
            title: 'Profil, şifre ve güvenlik',
            opensPage: true,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CustomerProfilePage(
                  state: state,
                  repository: repository,
                  onLogout: onLogout,
                  onUpdated: onUpdated,
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      SettingsGroup(
        children: [
          ThemeModeSetting(value: state.themeMode, onChanged: onThemeChanged),
          TextSizeSetting(value: state.textSize, onChanged: onTextSizeChanged),
          SettingsRow(
            icon: Icons.notifications_outlined,
            title: 'Bildirimler',
            opensPage: true,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => NotificationSettingsPage(
                  repository: repository,
                  onPhonePermission: onNotifications,
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 28),
      _heading(context, 'Sözleşmelerim'),
      const SizedBox(height: 14),
      CustomerContractCard(
        customer: state.currentCustomer,
        repository: repository,
      ),
      const SizedBox(height: 28),
      _heading(context, 'İletişim'),
      const SizedBox(height: 14),
      const CompanyContactCard(),
      const SizedBox(height: 14),
      const CompanyLinksCard(),
      const SizedBox(height: 14),
      const SettingsGroup(children: [AboutTile()]),
      const SizedBox(height: 24),
      LogoutButton(onPressed: onLogout),
      const SizedBox(height: 10),
      Center(
        child: TextButton(
          onPressed: () => openCompanyLink(context, companyPrivacy),
          style: TextButton.styleFrom(
            foregroundColor: AppGlass.textSecondary(context),
            textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 12),
          ),
          child: const Text('Gizlilik Politikası'),
        ),
      ),
    ],
  );
}
