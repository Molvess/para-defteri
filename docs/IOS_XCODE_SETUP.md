# Para Defteri — iOS ve Xcode Kurulum Rehberi

Bu rehber, Windows tarafındaki Android/Flutter projesini bozmadan macOS QEMU (`Quick Emulator`) sanal makinesinde ayrı bir Xcode çalışma klasörü kurmak ve ortak Dart değişikliklerini Windows'a güvenle geri almak için hazırlanmıştır.

## 1. Klasör Mimarisi

| Ortam | Yol | Amaç |
| --- | --- | --- |
| Paylaşımlı klasör | `ReimShare/para-defteri` | Windows ↔ macOS dosya köprüsü (`~/Desktop/ReimShare/para-defteri`) |
| Windows ana repo | `C:\Users\09pcr\Desktop\DOSYAS\para-defteri` | Android/Flutter geliştirme, mevcut `app/`, ikon ve `gradlew` dosyaları |
| macOS yerel Xcode alanı | `~/XcodeProjects/para-defteri-ios` | Yalnızca Mac yerel diskinde tutulan Xcode, `Pods` ve `DerivedData` kopyası |

- `Pods`, `.symlinks`, `ephemeral`, `DerivedData` ve `*.xcuserdata` klasörleri paylaşımlı klasöre taşınmaz; tüm CocoaPods ve Xcode derlemeleri yalnızca `~/XcodeProjects/para-defteri-ios` altında yapılır.
- `ReimShare` içinde proje yoksa kurulum betiği `~/XcodeProjects/.source-para-defteri` dizinine Git üzerinden (`feat/local-first-cloud` dalı) kaynak çeker.

## 2. Mac QEMU Sanal Makinesinde İlk Kurulum

macOS Terminal içinde paylaşımlı klasörde veya repo kökünde çalıştırın:

```sh
bash scripts/setup_macos_xcode.sh
```

Betik şu adımları sırayla uygular:

1. `xcodebuild`, `flutter`, `pod` ve `rsync` araçlarını kontrol eder.
2. Kaynağı `SHARE_DIR` üzerinden (yoksa Git önbellek deposundan) belirler.
3. `flutter_app/` klasörünü `rsync -a --delete` ile yerel `~/XcodeProjects/para-defteri-ios/flutter_app` içine aktarır (`build`, `.dart_tool`, `android/.gradle`, `ios/Pods`, `Generated.xcconfig`, `.git` vb. dışlanır).
4. `ios/Runner.xcodeproj/project.pbxproj` eksikse iOS kabuğunu oluşturur ve uyarır.
5. `flutter precache --ios`, `flutter pub get` ve `pod install` (hata halinde `--repo-update` ile) çalıştırır.
6. İstenirse Simulator derlemesini (`--no-codesign`) alır, uygun iPhone Simulator'ı başlatır ve `ios/Runner.xcworkspace` dosyasını Xcode ile açar.

Yapılandırılabilir ortam değişkenleri:

| Değişken | Varsayılan | Açıklama |
| --- | --- | --- |
| `SHARE_DIR` | `$HOME/Desktop/ReimShare/para-defteri` | Paylaşımlı kaynak klasör |
| `DEST_DIR` | `$HOME/XcodeProjects/para-defteri-ios` | Mac yerel Xcode hedef klasörü |
| `REPO_URL` | `https://github.com/Molvess/para-defteri.git` | Yedek Git deposu |
| `REPO_BRANCH` | `feat/local-first-cloud` | Yedek Git dalı |
| `BUILD_SIMULATOR` | `1` | `0` ise Simulator derlemesi atlanır |
| `BOOT_SIMULATOR` | `1` | `0` ise Simulator otomatik açılmaz |
| `OPEN_XCODE` | `1` | `0` ise Xcode otomatik açılmaz |

Intel/`x86_64` QEMU üzerinde Simulator derlemesini atlayıp doğrudan Xcode açmak için:

```sh
BUILD_SIMULATOR=0 bash scripts/setup_macos_xcode.sh
```

## 3. Xcode İmzalama ve Test

1. Xcode açıldığında sol panelde `Runner` projesini ve `Runner` target'ını seçin.
2. **Signing & Capabilities** sekmesinde **Automatically manage signing** kutusunu işaretleyin.
3. **Team** alanında **Personal Team** (ücretsiz Apple ID) seçin.
4. **Bundle Identifier** değerinin `com.molvess.paradefteri` olduğunu doğrulayın (`RunnerTests`: `com.molvess.paradefteri.RunnerTests`). Başka bir Apple ID'de aynı kimlik çakışırsa yalnızca kişisel test için sonuna geçici bir ek verin ve Windows reposuna geri almayın.
5. Minimum dağıtım hedefi (`IPHONEOS_DEPLOYMENT_TARGET`) `15.5` olarak ayarlanmıştır (`mobile_scanner` ve `supabase_flutter` uyumu).

- **Gerçek iPhone:** Cihazı bağlayıp Xcode üst çubuğundan seçin ve çalıştırın. Ücretsiz Personal Team profili 7 gün geçerlidir; süre dolunca Xcode'dan tekrar çalıştırarak yenileyin.
- **Simulator:** `open -a Simulator` veya Xcode cihaz listesinden kullanılabilir bir iPhone modeli seçin.

## 4. Windows Tarafına Güvenli Senkronizasyon

macOS'ta yapılan ortak Dart/asset değişikliklerini Windows reposuna almak için PowerShell'de önce önizleme (`-WhatIf`) çalıştırın:

```powershell
.\scripts\sync_from_reimshare.ps1 -WhatIf
```

Listeyi kontrol ettikten sonra gerçek kopyalama için `-WhatIf` olmadan çalıştırın:

```powershell
.\scripts\sync_from_reimshare.ps1
```

Farklı yol kullanmak gerekirse:

```powershell
.\scripts\sync_from_reimshare.ps1 -Source "C:\yol\ReimShare\para-defteri" -Destination "C:\Users\09pcr\Desktop\DOSYAS\para-defteri"
```

Güvenlik davranışları:

- Yalnızca `robocopy /E` kullanır; `/MIR` veya `/PURGE` kullanılmadığı için Windows'taki `app/`, ikon, `.gitignore` ve `gradlew` dosyaları silinmez.
- `.git`, `build`, `.dart_tool`, `.gradle`, `Pods`, `.symlinks`, `DerivedData`, `xcuserdata`, `ephemeral`, `local.properties`, `Generated.xcconfig`, `flutter_export_environment.sh`, `*.keystore`, `*.jks`, `*.p8`, `*.p12` ve `*.mobileprovision` otomatik dışlanır.
- `flutter_app\ios` varsayılan olarak Windows'a kopyalanmaz; yalnızca bilinçli şekilde gerekirse `-IncludeIos` ekleyin.
- `robocopy` çıkış kodları `0..7` başarılı, `8` ve üzeri hata olarak raporlanır.

## 5. iOS'a Özgü Notlar

- **`PHPicker`:** Kişi fotoğrafı seçimi sistem fotoğraf seçicisiyle yapılır; tüm galeriye geniş erişim gerekmez. Seçilen görsel `256x256` JPEG olarak küçültülüp saklanır.
- **`UIDocumentPicker`:** CSV/JSON yedek içe ve dışa aktarma işlemleri yalnızca kullanıcının seçtiği dosya/konuma `security-scoped resource` erişimiyle yapılır.
- **`UNUserNotificationCenter`:** iOS bekleyen yerel bildirim sınırından dolayı uygulama en fazla **60** bekleyen hatırlatıcı planlar. Android'e özgü kesin alarm (`exact alarm`) izni iOS'ta bulunmaz.
- **Supabase deep-link:** E-posta onay ve şifre sıfırlama dönüşleri `com.molvess.paradefteri://auth-callback/` şemasını (`Info.plist` içindeki `CFBundleURLTypes`) kullanır.
- **`mobile_scanner` ve Intel/`x86_64` QEMU Simulator uyarısı:** `mobile_scanner` (`7.5.1`) paketinin iOS tarafında kullandığı `GoogleMLKit` bağımlılığı `arm64`-only simulator kısıtı ve `EXCLUDED_ARCHS` nedeniyle Intel/`x86_64` QEMU Simulator derlemelerinde hata verebilir. Bu durumda `BUILD_SIMULATOR=0 bash scripts/setup_macos_xcode.sh` ile projeyi açıp gerçek iPhone üzerinde derleyin veya Apple Silicon bir Mac'te Simulator kullanın.
