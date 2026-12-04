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

Mevcut Flutter kurulumunun imzası farklıysa APK'yı onun üzerine kurmayın.
Telefon üzerinde güvenli deneme için önce normal Flutter release derlemesini
hazırlayın, ardından `android` klasöründe
`./gradlew :app:assembleRelease -PcloudTestInstall=true` çalıştırın. Üretilen
APK'nın paket kimliğini kurmadan önce kontrol edin. Bu paket
`com.molvess.para_defteri_flutter.cloudtest` kimliği ve ayrı yerel veri alanıyla
yan yana kurulur; normal derleme kimliği değişmez. Test sürümündeki kayıtlar
mevcut kurulumun kayıtları değildir.

Boş bir ikinci kurulumda buluttan geri yüklemeyi sınamak için aynı `android`
klasöründe `./gradlew :app:assembleRelease -PcloudRestoreInstall=true`
çalıştırın ve APK'nın paket kimliğini doğrulayın. Bu sürüm
`com.molvess.para_defteri_flutter.cloudrestore` kimliğiyle ayrı yerel veri
alanına kurulur. Derlemeler aynı APK çıkış yolunu kullandığından, her test
APK'sını diğer varyantı derlemeden önce ayrı bir adla kopyalayın.

Fotoğraf/dosya erişim onayları ve Play Protect mesajları için [güvenlik notları](SECURITY.md).

## Lisans

Bu sürüm de depo kökündeki [MIT Lisansı](../LICENSE) kapsamındadır. Kullanım, değişiklik ve paylaşım serbesttir; lisans ve telif bildirimleri korunmalıdır. Üçüncü taraf bağımlılıklar kendi lisanslarına tabidir.
