!/usr/bin/env bash
set -euo pipefail

# Mac uzerinde ayri bir Xcode calisma klasoru hazirlar.
# Windows APK projesine ve paylasimli klasore dokunmaz.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SHARE_DIR="${SHARE_DIR:-}"
DEFAULT_CLOUD_SHARE="$HOME/Desktop/ReimShare/para-defteri-cloud-src"
DEFAULT_SHARE_DIR="$HOME/Desktop/ReimShare/para-defteri"
DEST_DIR="${DEST_DIR:-$HOME/XcodeProjects/para-defteri-ios}"
REPO_URL="${REPO_URL:-https://github.com/Molvess/para-defteri.git}"
REPO_BRANCH="${REPO_BRANCH:-feat/local-first-cloud}"
OPEN_XCODE="${OPEN_XCODE:-1}"
BOOT_SIMULATOR="${BOOT_SIMULATOR:-1}"
BUILD_SIMULATOR="${BUILD_SIMULATOR:-1}"
SOURCE_CACHE_DIR="$HOME/XcodeProjects/.source-para-defteri"

TMP_LOG=""
cleanup() {
  if [[ -n "$TMP_LOG" && -f "$TMP_LOG" ]]; then
    rm -f "$TMP_LOG"
  fi
}
trap cleanup EXIT

say() {
  printf '[setup_macos_xcode] %s\n' "$1"
}

err() {
  printf '[setup_macos_xcode] HATA: %s\n' "$1" >&2
}

normalize_path() {
  local target="$1"
  if [[ -d "$target" ]]; then
    (cd "$target" && pwd -P)
  else
    printf '%s\n' "$target"
  fi
}

check_dependencies() {
  local missing=0

  if ! command -v xcodebuild >/dev/null 2>&1; then
    err "xcodebuild bulunamadi. App Store'dan Xcode kurun, ardindan 'sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer' ve 'sudo xcodebuild -license accept' calistirin."
    missing=1
  fi

  if ! command -v flutter >/dev/null 2>&1; then
    err "flutter bulunamadi. Flutter SDK kurup 'bin' klasorunu PATH'e ekleyin (or. Homebrew: 'brew install --cask flutter' veya https://docs.flutter.dev/get-started/install/macos)."
    missing=1
  fi

  if ! command -v pod >/dev/null 2>&1; then
    err "pod (CocoaPods) bulunamadi. 'brew install cocoapods' (veya 'sudo gem install cocoapods') ile kurun."
    missing=1
  fi

  if ! command -v rsync >/dev/null 2>&1; then
    err "rsync bulunamadi. 'xcode-select --install' veya 'brew install rsync' ile kurun."
    missing=1
  fi

  if [[ "$missing" -ne 0 ]]; then
    err "Eksik araclar tamamlandiktan sonra betigi tekrar calistirin."
    exit 1
  fi
}

resolve_source() {
  if [[ -n "$SHARE_DIR" && -f "$SHARE_DIR/flutter_app/pubspec.yaml" ]]; then
    SOURCE_DIR="$SHARE_DIR"
    SOURCE_KIND="Paylasimli klasor (SHARE_DIR)"
    return
  fi

  if [[ -f "$SCRIPT_DIR/para-defteri-cloud-src/flutter_app/ios/Runner.xcodeproj/project.pbxproj" ]]; then
    SOURCE_DIR="$SCRIPT_DIR/para-defteri-cloud-src"
    SOURCE_KIND="Paylasimli cloud+iOS kaynagi ($SCRIPT_DIR/para-defteri-cloud-src)"
    return
  fi

  if [[ -f "$DEFAULT_CLOUD_SHARE/flutter_app/ios/Runner.xcodeproj/project.pbxproj" ]]; then
    SOURCE_DIR="$DEFAULT_CLOUD_SHARE"
    SOURCE_KIND="Paylasimli cloud+iOS kaynagi (ReimShare)"
    return
  fi

  if [[ -f "$DEFAULT_SHARE_DIR/flutter_app/ios/Runner.xcodeproj/project.pbxproj" ]]; then
    SOURCE_DIR="$DEFAULT_SHARE_DIR"
    SOURCE_KIND="Paylasimli klasor (ReimShare/para-defteri)"
    return
  fi

  if ! command -v git >/dev/null 2>&1; then
    err "Guncel iOS kaynak klasoru bulunamadi ve git kurulu degil. SHARE_DIR yolunu kontrol edin veya 'xcode-select --install' ile git kurun."
    exit 1
  fi

  say "Paylasimli klasorde guncel iOS kaynaklari bulunamadi; Git deposu kullanilacak."
  mkdir -p "$HOME/XcodeProjects"

  if [[ -d "$SOURCE_CACHE_DIR/.git" ]]; then
    say "Mevcut kaynak deposu guncelleniyor: $SOURCE_CACHE_DIR ($REPO_BRANCH)"
    git -C "$SOURCE_CACHE_DIR" fetch origin "$REPO_BRANCH"
    git -C "$SOURCE_CACHE_DIR" checkout "$REPO_BRANCH"
    git -C "$SOURCE_CACHE_DIR" pull --ff-only origin "$REPO_BRANCH"
  else
    say "Kaynak depo klonlaniyor: $REPO_URL ($REPO_BRANCH) -> $SOURCE_CACHE_DIR"
    git clone --branch "$REPO_BRANCH" --single-branch "$REPO_URL" "$SOURCE_CACHE_DIR"
  fi

  if [[ ! -f "$SOURCE_CACHE_DIR/flutter_app/pubspec.yaml" ]]; then
    err "Kaynak depoda flutter_app/pubspec.yaml bulunamadi: $SOURCE_CACHE_DIR"
    exit 1
  fi

  SOURCE_DIR="$SOURCE_CACHE_DIR"
  SOURCE_KIND="Git onbellek deposu ($REPO_BRANCH)"
}

check_arch_mlkit_note() {
  local arch="$1"
  local log_file="$2"
  if [[ "$arch" == "x86_64" ]] && grep -Eqi 'MLKit|GoogleMLKit|EXCLUDED_ARCHS|arm64.*simulator|building for iOS Simulator' "$log_file"; then
    cat >&2 <<'EOF'
[setup_macos_xcode] BILGI (x86_64 Simulator):
  Bu Mac ortami x86_64 mimarisinde calisiyor. mobile_scanner bagimliliginin kullandigi
  GoogleMLKit pod'u iOS Simulator icin yalnizca arm64 slice sunabilir veya EXCLUDED_ARCHS
  ayari nedeniyle Intel Simulator derlemesi basarisiz olabilir.
  - Gercek iPhone uzerinde test icin: BUILD_SIMULATOR=0 bash scripts/setup_macos_xcode.sh
  - Ardindan Xcode'da Signing & Capabilities bolumunden Personal Team secip cihaza yukleyin.
EOF
  fi
}

main() {
  check_dependencies

  ARCH="$(uname -m)"
  say "Mimari: $ARCH"
  if [[ "$ARCH" == "x86_64" ]]; then
    say "Not: x86_64 (Intel/QEMU) ortaminda GoogleMLKit/mobile_scanner Simulator derlemesi kisitlanabilir."
  fi

  resolve_source

  local norm_source norm_dest
  norm_source="$(normalize_path "$SOURCE_DIR")"
  norm_dest="$(normalize_path "$DEST_DIR")"
  if [[ "$norm_source" == "$norm_dest" ]]; then
    err "DEST_DIR ile SOURCE_DIR ayni klasor olamaz: $norm_dest"
    exit 1
  fi

  say "Kaynak: $SOURCE_DIR ($SOURCE_KIND)"
  say "Hedef (Mac yerel): $DEST_DIR"

  mkdir -p "$DEST_DIR/flutter_app" "$DEST_DIR/docs"

  say "flutter_app klasoru yerel Xcode dizinine senkronize ediliyor..."
  rsync -a --delete \
    --exclude '.dart_tool' \
    --exclude 'build' \
    --exclude 'android/.gradle' \
    --exclude 'android/app/build' \
    --exclude 'android/local.properties' \
    --exclude 'ios/Pods' \
    --exclude 'ios/.symlinks' \
    --exclude 'ios/Flutter/ephemeral' \
    --exclude 'ios/Flutter/Generated.xcconfig' \
    --exclude 'ios/Flutter/flutter_export_environment.sh' \
    --exclude '*.xcuserdata' \
    --exclude 'DerivedData' \
    --exclude '.git' \
    "$SOURCE_DIR/flutter_app/" "$DEST_DIR/flutter_app/"

  if [[ -f "$SOURCE_DIR/docs/IOS_XCODE_SETUP.md" ]]; then
    rsync -a "$SOURCE_DIR/docs/IOS_XCODE_SETUP.md" "$DEST_DIR/docs/IOS_XCODE_SETUP.md"
  fi

  cd "$DEST_DIR/flutter_app"

  if [[ ! -f "ios/Runner.xcodeproj/project.pbxproj" ]]; then
    say "UYARI: ios/Runner.xcodeproj/project.pbxproj bulunamadi; iOS platform dosyalari yeniden olusturuluyor."
    flutter create --platforms=ios --org com.molvess --project-name para_defteri_flutter .
    say "UYARI: Yeni uretilen iOS klasorunde Bundle ID (com.molvess.paradefteri), iOS 15.5, Info.plist, Podfile ve AppDelegate.swift ayarlarini kontrol edin."
  fi

  say "Flutter iOS artefaktlari hazirlaniyor (flutter precache --ios)..."
  flutter precache --ios

  say "Dart/Flutter paketleri indiriliyor (flutter pub get)..."
  flutter pub get

  TMP_LOG="$(mktemp -t para_defteri_ios.XXXXXX)"
  say "CocoaPods bagimliliklari kuruluyor (pod install)..."
  (
    cd ios
    if ! pod install 2>&1 | tee "$TMP_LOG"; then
      say "pod install basarisiz oldu; --repo-update ile tekrar deneniyor..."
      pod install --repo-update 2>&1 | tee "$TMP_LOG"
    fi
  ) || {
    check_arch_mlkit_note "$ARCH" "$TMP_LOG"
    err "pod install tamamlanamadi."
    exit 1
  }
  check_arch_mlkit_note "$ARCH" "$TMP_LOG"

  SIM_BUILD_STATUS="atlandi (BUILD_SIMULATOR=$BUILD_SIMULATOR)"
  if [[ "$BUILD_SIMULATOR" == "1" ]]; then
    say "iOS Simulator derlemesi baslatiliyor (--no-codesign)..."
    cd "$DEST_DIR/flutter_app"
    if flutter build ios --simulator --no-codesign 2>&1 | tee "$TMP_LOG"; then
      check_arch_mlkit_note "$ARCH" "$TMP_LOG"
      SIM_BUILD_STATUS="basarili"
    elif [[ "$ARCH" == "x86_64" ]]; then
      check_arch_mlkit_note "$ARCH" "$TMP_LOG"
      say "UYARI: x86_64 Simulator derlemesi basarisiz oldu; gercek arm64 iOS hedefiyle kod imzasiz derleme deneniyor (flutter build ios --no-codesign)..."
      if flutter build ios --no-codesign 2>&1 | tee "$TMP_LOG"; then
        SIM_BUILD_STATUS="simulator atlandi (x86_64); arm64 device --no-codesign derlemesi basarili"
      else
        say "UYARI: arm64 --no-codesign derlemesi de basarisiz oldu; inceleme icin Xcode acilacak."
        SIM_BUILD_STATUS="basarisiz (Xcode icinden kontrol edin)"
      fi
    else
      check_arch_mlkit_note "$ARCH" "$TMP_LOG"
      err "Simulator derlemesi basarisiz oldu."
      exit 1
    fi
  fi

  SIM_STATUS="atlandi (BOOT_SIMULATOR=$BOOT_SIMULATOR)"
  if [[ "$BOOT_SIMULATOR" == "1" ]]; then
    if command -v xcrun >/dev/null 2>&1; then
      local sim_line sim_udid
      sim_line="$(xcrun simctl list devices available | grep -E 'iPhone.*\([0-9A-F-]{36}\)' | head -n 1 || true)"
      sim_udid="$(printf '%s\n' "$sim_line" | sed -nE 's/.*\(([0-9A-F-]{36})\).*/\1/p')"
      if [[ -n "$sim_udid" ]]; then
        say "iPhone Simulator baslatiliyor: $sim_line"
        if ! printf '%s\n' "$sim_line" | grep -q '(Booted)'; then
          xcrun simctl boot "$sim_udid" || true
        fi
        open -a Simulator || true
        SIM_STATUS="acildi ($sim_udid)"
      else
        say "UYARI: Kullanilabilir iPhone Simulator bulunamadi. Xcode > Settings > Components/Platforms altindan bir iOS Simulator runtime kurun."
        SIM_STATUS="bulunamadi"
      fi
    else
      say "UYARI: xcrun bulunamadi; Simulator baslatma atlandi."
      SIM_STATUS="xcrun yok"
    fi
  fi

  if [[ "$OPEN_XCODE" == "1" ]]; then
    if [[ -d "$DEST_DIR/flutter_app/ios/Runner.xcworkspace" ]]; then
      say "Xcode aciliyor: $DEST_DIR/flutter_app/ios/Runner.xcworkspace"
      open -a Xcode "$DEST_DIR/flutter_app/ios/Runner.xcworkspace"
    else
      say "UYARI: Runner.xcworkspace bulunamadi; Xcode otomatik acilmadi."
    fi
  fi

  cat <<EOF

=== Kurulum Ozeti ===
Kaynak klasor     : $SOURCE_DIR ($SOURCE_KIND)
Xcode proje yolu  : $DEST_DIR/flutter_app/ios/Runner.xcworkspace
Mimari            : $ARCH
Simulator derleme : $SIM_BUILD_STATUS
Simulator durumu  : $SIM_STATUS

Sonraki adim (Xcode imzalama):
1. Sol panelden 'Runner' projesini ve 'Runner' target'ini secin.
2. 'Signing & Capabilities' sekmesinde 'Automatically manage signing' secenegini isaretleyin.
3. Team olarak 'Personal Team' (ucretsiz Apple ID) secin.
4. Bundle Identifier degerinin 'com.molvess.paradefteri' oldugunu dogrulayin (cakisma varsa gecici olarak sonuna benzersiz bir ek ekleyebilirsiniz).
EOF
}

main "$@"
