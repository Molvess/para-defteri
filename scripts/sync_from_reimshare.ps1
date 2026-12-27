param(
    [string]$Source = "$env:USERPROFILE\Desktop\ReimShare\para-defteri",
    [string]$Destination = "C:\Users\09pcr\Desktop\DOSYAS\para-defteri",
    [switch]$WhatIf,
    [switch]$IncludeIos
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-CleanDirectory {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Label
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "$Label klasörü bulunamadı: $Path"
    }

    $full = [System.IO.Path]::GetFullPath($Path)
    if ($full.Length -gt 3) {
        $full = $full.TrimEnd('\', '/')
    }
    return $full
}

try {
    $srcPath = Resolve-CleanDirectory -Path $Source -Label 'Kaynak'
    $dstPath = Resolve-CleanDirectory -Path $Destination -Label 'Hedef'
}
catch {
    Write-Error $_.Exception.Message
    exit 1
}

if ([string]::Equals($srcPath, $dstPath, [System.StringComparison]::OrdinalIgnoreCase)) {
    Write-Error "Kaynak ve hedef klasör aynı olamaz: $srcPath"
    exit 1
}

$excludeDirs = @(
    '.git',
    'build',
    '.dart_tool',
    '.gradle',
    'Pods',
    '.symlinks',
    'DerivedData',
    'xcuserdata',
    '*.xcuserdata',
    'ephemeral'
)

if (-not $IncludeIos) {
    $excludeDirs += 'ios'
}

$excludeFiles = @(
    'local.properties',
    'Generated.xcconfig',
    'flutter_export_environment.sh',
    '*.keystore',
    '*.jks',
    '*.p8',
    '*.p12',
    '*.mobileprovision'
)

# Guvenli kopyalama: /E kullanilir, /MIR veya /PURGE ASLA kullanilmaz.
$robocopyArgs = @(
    $srcPath,
    $dstPath,
    '/E',
    '/R:2',
    '/W:2',
    '/NP',
    '/XD'
) + $excludeDirs + @('/XF') + $excludeFiles

if ($WhatIf) {
    $robocopyArgs += '/L'
}

Write-Host "Kaynak      : $srcPath"
Write-Host "Hedef       : $dstPath"
Write-Host ("Mod         : " + ($(if ($WhatIf) { 'Önizleme (-WhatIf /L, dosya yazılmaz)' } else { 'Gerçek kopyalama (/E, hedef silinmez)' })))
Write-Host ("ios klasörü : " + ($(if ($IncludeIos) { 'Dahil (-IncludeIos)' } else { 'Hariç (yalnızca Mac tarafında tutulur)' })))
Write-Host ""

& robocopy @robocopyArgs
$code = $LASTEXITCODE

Write-Host ""
Write-Host "=== Senkronizasyon Özeti ==="
Write-Host "robocopy çıkış kodu: $code"

if ($code -ge 8) {
    Write-Error "Senkronizasyon hatayla sonuçlandı (robocopy kodu: $code). Yukarıdaki çıktıyı kontrol edin."
    exit $code
}

if ($code -eq 0) {
    Write-Host "Durum: Tüm uygun dosyalar zaten güncel; kopyalanan veya değişen dosya yok."
}
else {
    if ($code -band 1) {
        if ($WhatIf) {
            Write-Host "Durum: Kopyalanacak yeni veya güncel dosyalar tespit edildi (önizleme modunda yazılmadı)."
        }
        else {
            Write-Host "Durum: Yeni veya güncellenen dosyalar hedefe güvenli şekilde kopyalandı."
        }
    }
    if ($code -band 2) {
        Write-Host "Bilgi: Hedefte kaynakta olmayan ek dosya/klasörler bulundu ve korundu (silinmedi)."
    }
    if ($code -band 4) {
        Write-Host "Bilgi: Bazı dosya/klasörlerde uyuşmazlık tespit edildi; yukarıdaki listeyi gözden geçirin."
    }
}

Write-Host ("Dışlanan klasörler : " + ($excludeDirs -join ', '))
Write-Host ("Dışlanan dosyalar  : " + ($excludeFiles -join ', '))
if (-not $IncludeIos) {
    Write-Host "Not: flutter_app\ios klasörü atlandı. Windows'a almak için yalnızca gerektiğinde -IncludeIos ekleyin."
}
exit 0
