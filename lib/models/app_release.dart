class AppRelease {
  const AppRelease(this.version, this.date, this.notes);

  final String version;
  final String date;
  final List<String> notes;
}

/// Newest first; the first entry is this build. Tests keep it in step with
/// `pubspec.yaml` and the text for both stores in `fastlane/release_notes.txt`,
/// and every note short enough for one line on a 360 px wide phone.
const appReleases = [
  AppRelease('1.0.30', '30 Aralık 2026', [
    'Şirket telefonu 444 6 954 oldu.',
    'Hesap ekstresi PDF olarak açılır.',
    'İnternet kesilince oturum kapanmaz.',
    'Ödeme hatırlatma tutarı düzeltildi.',
  ]),
  AppRelease('1.0.28 ve 1.0.29', '29 Aralık 2026', [
    'Mesajlaşma sistemi geliştirildi.',
    'Bildirim ayarları güncellendi.',
    'Yurt dışı numarası desteği eklendi.',
    'Yabancı kimlik ve pasaport eklendi.',
    'Arayüz iyileştirildi.',
  ]),
  AppRelease('1.0.27', '27 Aralık 2026', [
    'Uygulama daha akıcı hâle getirildi.',
    'Sohbetler tam sayfa açılır.',
    'Fotoğraf ve PDF uygulamada açılır.',
    'Ödeme bilgileri sayfası eklendi.',
  ]),
  AppRelease('1.0.26', '20 Aralık 2026', [
    'iPhone’da anlık bildirimler eklendi.',
    'Satış danışmanınız otomatik atanır.',
    'Ana ekran hizalaması düzeltildi.',
  ]),
  AppRelease('1.0.25', '19 Aralık 2026', [
    'Hesabım ekranı yenilendi.',
    'Adres için harita seçimi eklendi.',
    'Web sitemiz bağlantılara eklendi.',
  ]),
  AppRelease('1.0.24', '19 Aralık 2026', ['Hakkında bölümü eklendi.']),
  AppRelease('1.0.23', '19 Aralık 2026', [
    'Sözleşmeyi hesaba bağlama eklendi.',
    'İnşa süreci videoları eklendi.',
    'Yazı tipi ve görünüm yenilendi.',
  ]),
  AppRelease('1.0.22', '28 Kasım 2026', [
    'App Store’daki ilk sürüm.',
    'Bilgi güncelleme, PDF ve hesap silme.',
    'e-Demirtürk ödeme planı eşleştirmesi.',
    'Kısmi ödemeler ve yazı boyutu ayarı.',
    'Kayıtta gizlilik onayı eklendi.',
  ]),
  AppRelease('1.0.15', '27 Kasım 2026', [
    'iPhone sürümü hazırlandı.',
    'Yönetime müşteri ekranı önizlemesi.',
    'Bildirim ve güvenlik iyileştirmeleri.',
    'Şirket bağlantıları eklendi.',
  ]),
  AppRelease('1.0.11', '14 Kasım 2026', [
    'Veri erişim izinleri sıkılaştırıldı.',
    'Banka hesabı hatası giderildi.',
  ]),
  AppRelease('1.0.10', '13 Kasım 2026', ['Şifre girişi hatası giderildi.']),
  AppRelease('1.0.9', '13 Kasım 2026', ['Telefon numarasıyla giriş eklendi.']),
  AppRelease('1.0.8', '12 Kasım 2026', ['Sözleşme eşleştirme eklendi.']),
  AppRelease('1.0.3', '12 Kasım 2026', ['Uygulama sunucuya bağlandı.']),
  AppRelease('1.0.0', '5 Kasım 2026', ['İlk tasarım sürümü.']),
];

/// Berkant and Murat. Staff IDs are assigned by the server; names can change.
bool canSeeReleaseHistory(String? staffId) =>
    const {'Y202600/BER', 'Y202600/MUR'}.contains(staffId?.trim());
