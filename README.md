# Para Defteri

Herkesin faydalanabilmesi için geliştirilen, MIT lisanslı açık kaynak borç/alacak takip uygulaması. Kayıtlar cihazda yerel olarak saklanır; Flutter sürümünde isteğe bağlı Supabase hesabı ve bulut eşitlemesi bulunur.

## Son sürüm (v1.2.2 — Bulut eşitleme ve EvdeyimSendeyim)

Son Android paketi: [Para Defteri APK](apk/para-defteri.apk) (`v1.2.2+15`, uygulama kimliği `com.molvess.para_defteri_flutter.cloudrestore`). Önceki bulut sürümlerinin üzerine yerel kayıtları koruyarak kurulur; telefonda görünen adı **Para Defteri**'dir.

- **EvdeyimSendeyim (Issue #1):** Bireysel karşılıklı onaylı borçlar ("Ödedim" / "Teslim aldım") ve grup harcama paylaşımı (süreli/yenilenebilir `XXXX-XXXX` davet kodu, eşit/özel kuruş hassasiyetli bölüştürme, ödeyenin kendi payının borç oluşturmaması, harcama değişikliğinde yalnızca etkilenenlere seçici yeniden onay, kişisel borç/IBAN/fotoğraf izolasyonu).
- **QR & UX:** Kişi kodu (`PD-XXXXXX`) ve grup davet kodu için QR göster/tara, davet kodunda 4 hane sonrası otomatik `-`, QR taramada doğrudan katılım akışı, çaktırmadan arka plan yenileme, tıklanabilir `Aktif Alacak / Aktif Verecek / Net Durum` özet pop-up'ları. Ayrıntılar [EvdeyimSendeyim teknik notlarında](docs/EVDEYIM_SENDEYIM.md).

Eski **Bulut Test** ve özgün `com.molvess.para_defteri_flutter` kurulumları ayrı veri alanlarına sahiptir. Bu APK onların üzerine kurulamaz. Onlardaki kayıtlar gerekiyorsa uygulama içinden JSON yedeği alın; kayıtları denetlemeden eski uygulamaları kaldırmayın.

Canlı testlerde e-posta kaydı, iki kurulum arası eşitleme, çevrimdışı kuyruk ve geçmişten geri alma çalıştı. 1.1.9 kaynak sürümünde çakışan kayıtlar Hesap ve yedekleme ekranında karşılaştırılır. Android, bağlı hesap için ağ varken yaklaşık 30 dakikalık aralıklarla arka plan görevi planlar. Çalışma zamanı cihazın pil ve ağ koşullarına bağlıdır. Android otomatik yedekleme ve cihaz aktarımı kapalıdır. Hesaba bağlanmamış kayıtları korumak için uygulamayı kaldırmadan önce JSON yedeği alın. Yeni cihazda geri yükleme ve arka plan görevleri için canlı doğrulama bekleniyor. Ayrıntılı durum [bulut yol haritasında](docs/ONLINE_ROADMAP.md). Hata bildirimi açarken gerçek JSON yedeği, fotoğraf, IBAN veya borç bilgisi paylaşmayın.

Issue #2 için hesap ekranındaki eşitleme göstergesi, okunur tarih, kişi silme, şifre görünürlüğü ve doğrudan IBAN seçimi eklendi. Yerel değişiklikler açık uygulamada otomatik eşitlenir; ağ yoksa kuyruğa alınır. Kişi fotoğrafı yerel JSON kaydında ve hesap bağlıyken buluta gönderilen kişi verisinde tutulur. Kişi silme, bağlı borçlar varken engellenir; önce ilgili borçlar kaldırılmalıdır. Bu derlemeler deneme sürümüdür; gerçek verilerin farklı cihazda fotoğraf ve hatırlatıcılarla geri gelişini ayrıca doğrulayın.

Hesaptan çıkış yerel defteri silmez; hesap bağlı kayıtların buluta gönderimi yeniden giriş yapılana kadar durur. Hesap kapalıyken toplu silme yalnızca cihazı temizler; sonraki girişte boş defter bulutun son durumundan geri alınır. Hesap açıkken toplu silme buluta da eşitlenir. Ana ekranda aşağı çekmek, içeriklerin arkasındaki hafif deniz tonlu gradyan, hareketli dalgalar ve yenileme göstergesiyle eşitlemeyi başlatır. Giriş ve kayıt alanları yerel olarak doğrulanır; kimlik doğrulama hataları Türkçe mesaj kutusunda gösterilir. Aktarım geçmişi kişi ve borç ayrıntıları yerine buluta gönderme, buluttan alma ve JSON/CSV dosya işlemlerini özetler. Önceki sürümün buluta gönderdiği silme işlemleri için, bekleyen işlem yokken hesap ekranında bulut geçmişinden kurtarma seçeneği vardır. Araçlar menüsünde JSON/CSV aktarımı tek başlık altındadır; Keep aktarımı kaldırıldı. Uygulamayı kaldırmadan önce JSON yedeği alın.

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
