class AppRelease {
  const AppRelease(this.version, this.date, this.notes);

  final String version;
  final String date;
  final List<String> notes;
}

/// Newest first; the first entry is this build. Tests keep it in step with
/// `pubspec.yaml` and the App Store text in `fastlane/release_notes.txt`.
const appReleases = [
  AppRelease('1.0.24', '19 Aralık 2026', [
    'Ayarlar’a Hakkında bölümü eklendi: uygulama sürümünüzü ve yenilikleri görebilirsiniz.',
    'Hesabım ekranı ve açılır menüler yenilendi.',
    'Şirket telefonumuz 444 6 954 oldu.',
  ]),
  AppRelease('1.0.23', '19 Aralık 2026', [
    'T.C. kimlik veya vergi numaranızla sözleşmenizi ve ödeme planınızı hesabınıza bağlayabilirsiniz.',
    'Projenizin inşa sürecini gösteren videoları uygulamadan izleyebilirsiniz.',
    'Yazı tipi ve görünüm yenilendi.',
  ]),
  AppRelease('1.0.22', '28 Kasım 2026', [
    'App Store’da yayımlanan ilk sürüm.',
    'Hesap ayarları: bilgileri güncelleme, verileri PDF indirme ve hesabı silme.',
    'Ödeme planı e-Demirtürk ile eşleştirilebiliyor, kısmi ödemeler görünüyor.',
    'Taksit listesi sadeleşti, yazı boyutu seçeneği eklendi.',
    'Kayıtta Gizlilik Politikası onayı eklendi.',
  ]),
  AppRelease('1.0.15', '27 Kasım 2026', [
    'iPhone sürümünün hazırlığı tamamlandı.',
    'Yönetim, müşteri ekranını önizleyebiliyor.',
    'Bildirimler, oturum güvenliği ve hata mesajları iyileştirildi.',
    'Şirket bağlantıları eklendi.',
  ]),
  AppRelease('1.0.11', '14 Kasım 2026', [
    'Müşteri verilerinin erişim izinleri sıkılaştırıldı.',
    'Banka hesabı tanımlı olmadığında oluşan sorun giderildi.',
  ]),
  AppRelease('1.0.10', '13 Kasım 2026', ['Şifre girişindeki sorun giderildi.']),
  AppRelease('1.0.9', '13 Kasım 2026', ['Telefon numarasıyla giriş eklendi.']),
  AppRelease('1.0.8', '12 Kasım 2026', [
    'Sözleşme eşleştirme eklendi, telefon numarası girişi iyileştirildi.',
  ]),
  AppRelease('1.0.3', '12 Kasım 2026', [
    'Uygulama sunucuya bağlandı: hesaplar, sözleşmeler, mesajlar ve dekontlar.',
  ]),
  AppRelease('1.0.0', '5 Kasım 2026', ['İlk tasarım sürümü.']),
];

/// Berkant and Murat. Staff IDs are assigned by the server; names can change.
bool canSeeReleaseHistory(String? staffId) =>
    const {'Y202600/BER', 'Y202600/MUR'}.contains(staffId?.trim());
