# Para Defteri

Herkesin faydalanabilmesi için geliştirilen, MIT lisanslı açık kaynak borç/alacak takip uygulaması. Kayıtlar cihazda yerel olarak saklanır; Flutter sürümünde isteğe bağlı Supabase hesabı ve bulut eşitlemesi bulunur.

## Bulut deneme dalı

Bu dal geliştirme aşamasındadır. Doğrudan indirilebilen iki Android APK'sı:

| APK | Paket kimliği | Kullanım |
| --- | --- | --- |
| [Para Defteri Bulut Test](apk/para-defteri-bulut-test.apk) | `com.molvess.para_defteri_flutter.cloudtest` | İlk bağımsız test kurulumu |
| [Para Defteri Geri Yükleme Test](apk/para-defteri-geri-yukleme-test.apk) | `com.molvess.para_defteri_flutter.cloudrestore` | Boş kurulumdan geri yükleme ve ikinci kurulum testi |

İki APK da aynı uygulama kodunu ve JSON içe aktarma çakışması düzeltmesini içerir. Ayrı yerel veritabanları kullanırlar. Mevcut `com.molvess.para_defteri_flutter` kurulumunun imzası bu derlemelerden farklıdır; onu kaldırmayın veya üzerine bu APK'ları yüklemeye çalışmayın. Mevcut kayıtları taşımadan önce uygulama içinden JSON yedeği alın. JSON içe aktarma mevcut kayıtlarla birleştirme yapar; hesap bağlama ve bulut eşitlemesini ayrıca başlatmanız gerekir.

Canlı testlerde e-posta kaydı, iki kurulum arası eşitleme, çevrimdışı kuyruk ve geçmişten geri alma çalıştı. Fotoğraf, IBAN ve hatırlatıcıların tümüyle yeni kurulumda geri gelmesi, eşzamanlı düzenleme ve uygulama kapalıyken eşitleme hâlâ inceleniyor. Ayrıntılı durum [bulut yol haritasında](docs/ONLINE_ROADMAP.md). Hata bildirimi açarken gerçek JSON yedeği, fotoğraf, IBAN veya borç bilgisi paylaşmayın.

Issue #2 için hesap ekranındaki eşitleme göstergesi, okunur tarih, kişi silme, şifre görünürlüğü ve doğrudan IBAN seçimi eklendi. Yerel değişiklikler açık uygulamada otomatik eşitlenir; ağ yoksa kuyruğa alınır. Kişi fotoğrafı yerel JSON kaydında ve hesap bağlıyken buluta gönderilen kişi verisinde tutulur. Kişi silme, bağlı borçlar varken engellenir; önce ilgili borçlar kaldırılmalıdır. Bu derlemeler deneme sürümüdür; gerçek verilerin farklı cihazda fotoğraf ve hatırlatıcılarla geri gelişini ayrıca doğrulayın.

Hesaptan çıkış yerel defteri silmez; hesap bağlı kayıtların buluta gönderimi yeniden giriş yapılana kadar durur. Araçlar menüsünde JSON/CSV aktarımı tek başlık altındadır; Keep aktarımı kaldırıldı. Toplu silme iki onay ister ve bağlı hesaptaki silme işlemlerini eşitleme kuyruğuna yazar. Uygulamayı kaldırmadan önce JSON yedeği alın.

## Sürümler

- **Flutter / Dart:** [flutter_app](flutter_app/) — kişi fotoğrafları, çoklu IBAN, borç düzenleme, filtreler, kişi toplamları ve CSV/JSON yedekleme. [Kurulum ve veri taşıma notları](flutter_app/NOTES.md).
- **Kotlin / Jetpack Compose:** `app/` — Room tabanlı ilk Android sürümü. Flutter sürümünden bağımsızdır; iki uygulama birlikte kurulabilir.

## Flutter APK derleme

Flutter SDK, JDK 21 ve Android SDK bulunan bir ortamda:

```bash
cd flutter_app
flutter pub get
flutter test
flutter build apk --release
```

APK: `flutter_app/build/app/outputs/flutter-apk/app-release.apk` (depo köküne göre).

Mevcut Flutter yapılandırması yerel kurulum için debug anahtarıyla imzalanmış release/AOT APK üretir. Mağaza dağıtımı için kendi kalıcı yayın anahtarınızı yapılandırın. Güncellemelerde aynı imzayı kullanın; mevcut kayıtları korumak için uygulamayı kaldırmayın.

## Kotlin APK derleme

Proje Gradle wrapper içerir; Android Studio zorunlu değildir. JDK 21 ve Android SDK bulunan bir ortamda:

```bash
./gradlew assembleDebug
```

Oluşan APK: `app/build/outputs/apk/debug/app-debug.apk`

Release APK/AAB için imza anahtarı ve `KEYSTORE_PATH`, `STORE_PASSWORD`, `KEY_PASSWORD` ortam değişkenleri ayrıca yapılandırılmalıdır. Bu gizli bilgiler repoya eklenmemelidir.

## Katkı ve gizlilik

Hata bildirimleri, öneriler ve pull request'ler memnuniyetle karşılanır. Issue, ekran görüntüsü veya örnek yedek paylaşırken gerçek kişi adı, IBAN, fotoğraf ve borç bilgilerini gizleyin. Veritabanlarını, kişisel yedekleri ve imza anahtarlarını repoya eklemeyin.

## Lisans

Projenin özgün kodu [MIT Lisansı](LICENSE) ile sunulur. Lisans ve telif bildirimlerini koruyarak kişisel veya ticari amaçla kullanabilir, değiştirebilir ve paylaşabilirsiniz. Yazılım garanti verilmeden sunulur. Üçüncü taraf bağımlılıklar kendi lisanslarına tabidir.
