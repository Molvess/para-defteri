# Para Defteri Flutter

Mevcut Kotlin/Compose uygulamasından bağımsız, Dart/Flutter ile hazırlanmış Android sürümü. Ayrı uygulama kimliğiyle birlikte kurulabilir; mevcut uygulamanın verilerini değiştirmez.

Kurulum, eski CSV kayıtlarını taşıma, yedekleme, derleme ve performans sınırları için [uygulama notlarına](NOTES.md) bakın.

```sh
flutter pub get
dart analyze --fatal-infos
flutter test
flutter build apk --release
```

APK: `build/app/outputs/flutter-apk/app-release.apk`.

Normal Android derlemesi bu projenin herkese açık Supabase URL'sini ve
publishable anahtarını içerir; hesap ve çevrimiçi yedekleme ekranı açılır.
Brevo SMTP anahtarı yalnızca Supabase sunucusunda tutulur. Başka bir Supabase
projesi için `--dart-define=SUPABASE_URL=...` ve
`--dart-define=SUPABASE_PUBLISHABLE_KEY=...` kullanın.

Derlemenin uygulama kimliği `com.molvess.para_defteri_flutter.cloudrestore`.
Önceki Geri Yükleme Test kurulumu bu APK ile güncellenir. Eski Bulut Test ve
özgün Flutter kurulumları farklı paket kimlikleriyle kalır; onların yerel
verilerini bu APK otomatik devralmaz. Eski kurulumları kaldırmadan önce JSON
yedeği alın ve yeni uygulamadaki kayıtları kontrol edin.

Fotoğraf/dosya erişim onayları ve Play Protect mesajları için [güvenlik notları](SECURITY.md).

## Lisans

Bu sürüm de depo kökündeki [MIT Lisansı](../LICENSE) kapsamındadır. Kullanım, değişiklik ve paylaşım serbesttir; lisans ve telif bildirimleri korunmalıdır. Üçüncü taraf bağımlılıklar kendi lisanslarına tabidir.
