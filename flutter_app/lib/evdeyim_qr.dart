import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

const Color _scannerAccent = Color(0xff0d9488);

abstract final class EvdeyimQrCodec {
  static final RegExp _nonAlnum = RegExp(r'[^A-Za-z0-9]');
  static final RegExp _inviteShape = RegExp(r'^[A-Za-z0-9]{4}-?[A-Za-z0-9]{4}$');
  static final RegExp _userCodeShape = RegExp(
    r'^PD-?[A-Za-z0-9]{6}$',
    caseSensitive: false,
  );
  static final RegExp _emailShape = RegExp(
    r'^[^\s@:/]+@[^\s@:/]+\.[^\s@:/]+$',
  );

  static String _alnumUpper(String raw) =>
      raw.replaceAll(_nonAlnum, '').toUpperCase();

  static String _normalizeUserCode(String raw) {
    final clean = _alnumUpper(raw);
    if (clean.length == 8 && clean.startsWith('PD')) {
      return 'PD-${clean.substring(2)}';
    }
    return raw.trim().toUpperCase();
  }

  static String normalizeInviteCode(String raw) {
    final clean = _alnumUpper(raw);
    if (clean.length == 8) {
      return '${clean.substring(0, 4)}-${clean.substring(4)}';
    }
    return raw.trim().toUpperCase();
  }

  static String encodeGroupInvite(String code) =>
      'paradefteri://invite/${normalizeInviteCode(code)}';

  static String encodeUserCode(String userCode) =>
      'paradefteri://user/${_normalizeUserCode(userCode)}';

  static String? parseGroupInvite(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.contains('://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null ||
          uri.scheme.toLowerCase() != 'paradefteri' ||
          uri.host.toLowerCase() != 'invite') {
        return null;
      }
      final segments = uri.pathSegments
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
      if (segments.length != 1) return null;
      final candidate = segments.first;
      if (!_inviteShape.hasMatch(candidate)) return null;
      final clean = _alnumUpper(candidate);
      return '${clean.substring(0, 4)}-${clean.substring(4)}';
    }

    if (!_inviteShape.hasMatch(trimmed)) return null;
    final clean = _alnumUpper(trimmed);
    if (clean.startsWith('PD')) return null;
    return '${clean.substring(0, 4)}-${clean.substring(4)}';
  }

  static String? parseUserIdentifier(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.contains('://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null ||
          uri.scheme.toLowerCase() != 'paradefteri' ||
          uri.host.toLowerCase() != 'user') {
        return null;
      }
      final segments = uri.pathSegments
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList(growable: false);
      if (segments.length != 1) return null;
      return _parseRawUserIdentifier(segments.first.trim());
    }

    return _parseRawUserIdentifier(trimmed);
  }

  static String? _parseRawUserIdentifier(String value) {
    if (value.isEmpty) return null;
    if (_userCodeShape.hasMatch(value)) {
      final clean = _alnumUpper(value);
      return 'PD-${clean.substring(2)}';
    }
    if (value.contains('@') &&
        _emailShape.hasMatch(value) &&
        !value.startsWith('.') &&
        !value.endsWith('.') &&
        !value.contains('..')) {
      final atIndex = value.indexOf('@');
      final localPart = value.substring(0, atIndex);
      final domain = value.substring(atIndex + 1);
      if (localPart.endsWith('.') ||
          domain.startsWith('.') ||
          domain.endsWith('.')) {
        return null;
      }
      return value.toLowerCase();
    }
    return null;
  }
}

class InviteCodeInputFormatter extends TextInputFormatter {
  static final RegExp _nonAlnum = RegExp(r'[^A-Za-z0-9]');
  static final RegExp _inviteUriToken = RegExp(
    r'paradefteri://invite/[^\s]+',
    caseSensitive: false,
  );
  static final RegExp _invitePrefix = RegExp(
    r'paradefteri://invite/',
    caseSensitive: false,
  );

  const InviteCodeInputFormatter();

  static String _extractAlnum(String input) =>
      input.replaceAll(_nonAlnum, '').toUpperCase();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final rawNewText = newValue.text;
    final lower = rawNewText.toLowerCase();

    if (lower.contains('paradefteri://invite/')) {
      final direct = EvdeyimQrCodec.parseGroupInvite(rawNewText);
      if (direct != null) {
        return TextEditingValue(
          text: direct,
          selection: TextSelection.collapsed(offset: direct.length),
        );
      }
      final match = _inviteUriToken.firstMatch(rawNewText);
      if (match != null) {
        final fromToken = EvdeyimQrCodec.parseGroupInvite(match.group(0)!);
        if (fromToken != null) {
          return TextEditingValue(
            text: fromToken,
            selection: TextSelection.collapsed(offset: fromToken.length),
          );
        }
      }
      final prefixMatch = _invitePrefix.firstMatch(rawNewText);
      if (prefixMatch != null) {
        final tail = rawNewText.substring(prefixMatch.end);
        final tailAlnum = _extractAlnum(tail);
        final capped = tailAlnum.length > 8
            ? tailAlnum.substring(0, 8)
            : tailAlnum;
        final formatted = capped.length >= 4
            ? '${capped.substring(0, 4)}-${capped.substring(4)}'
            : capped;
        return TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: formatted.length),
        );
      }
    }

    final oldAlnum = _extractAlnum(oldValue.text);
    final extracted = _extractAlnum(rawNewText);
    final alnum = extracted.length > 8 ? extracted.substring(0, 8) : extracted;

    final selectionValid =
        newValue.selection.isValid && newValue.selection.extentOffset >= 0;
    final rawCursor = selectionValid
        ? newValue.selection.extentOffset.clamp(0, rawNewText.length)
        : rawNewText.length;
    final alnumBeforeCursor = _extractAlnum(
      rawNewText.substring(0, rawCursor),
    ).length.clamp(0, alnum.length);

    final String formatted;
    var hasTrailingDash = false;

    if (alnum.length > 4) {
      formatted = '${alnum.substring(0, 4)}-${alnum.substring(4)}';
    } else if (alnum.length == 4) {
      final keepOrAddDash =
          oldAlnum.length < 4 ||
          rawNewText.endsWith('-') ||
          (oldValue.text.endsWith('-') &&
              rawNewText.length >= oldValue.text.length);
      if (keepOrAddDash) {
        formatted = '$alnum-';
        hasTrailingDash = true;
      } else {
        formatted = alnum;
      }
    } else {
      formatted = alnum;
    }

    final int cursor;
    if (!selectionValid) {
      cursor = formatted.length;
    } else if (formatted.length <= 4) {
      cursor = alnumBeforeCursor.clamp(0, formatted.length);
    } else if (hasTrailingDash) {
      cursor = alnumBeforeCursor >= 4 ? 5 : alnumBeforeCursor.clamp(0, 4);
    } else if (alnumBeforeCursor <= 4) {
      cursor = alnumBeforeCursor.clamp(0, 4);
    } else {
      cursor = (alnumBeforeCursor + 1).clamp(0, formatted.length);
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }
}

Future<void> showEvdeyimQrDialog(
  BuildContext context, {
  required String title,
  required String subtitle,
  required String qrData,
  required String displayCode,
  String? extraCaption,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) {
    final theme = Theme.of(dialogContext);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(dialogContext).width;
    final contentWidth = (screenWidth - 96).clamp(220.0, 340.0);
    final qrSize = (contentWidth - 22).clamp(140.0, 220.0);
    final trimmedSubtitle = subtitle.trim();
    final trimmedCaption = extraCaption?.trim();

    Future<void> copyCode() async {
      try {
        await Clipboard.setData(ClipboardData(text: displayCode));
        if (!dialogContext.mounted) return;
        final messenger = ScaffoldMessenger.maybeOf(dialogContext);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          const SnackBar(content: Text('Kod kopyalandı.')),
        );
      } catch (_) {
        if (!dialogContext.mounted) return;
        final messenger = ScaffoldMessenger.maybeOf(dialogContext);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          const SnackBar(
            content: Text('Kod kopyalanamadı. Üzerine basılı tutarak seçin.'),
          ),
        );
      }
    }

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      title: Text(title),
      content: SizedBox(
        width: contentWidth,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (trimmedSubtitle.isNotEmpty) ...[
                Text(
                  trimmedSubtitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: scheme.onSurface.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xff425466)
                        : const Color(0xffcbd5e1),
                  ),
                ),
                child: SizedBox.square(
                  dimension: qrSize,
                  child: QrImageView(
                    data: qrData,
                    version: QrVersions.auto,
                    size: qrSize,
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.all(8),
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                    semanticsLabel: title,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Colors.black,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Colors.black,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xff3b4d60)
                        : const Color(0xffd7e0ea),
                  ),
                ),
                child: SelectableText(
                  displayCode,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.6,
                  ),
                ),
              ),
              if (trimmedCaption != null && trimmedCaption.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  trimmedCaption,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurface.withValues(alpha: 0.72),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: copyCode,
          icon: const Icon(Icons.copy_outlined, size: 18),
          label: const Text('Kopyala'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Kapat'),
        ),
      ],
    );
  },
);

Future<String?> scanEvdeyimQrCode(
  BuildContext context, {
  required String title,
  required String hint,
  required String? Function(String raw) parse,
}) => Navigator.of(context).push<String>(
  MaterialPageRoute<String>(
    builder: (_) => EvdeyimQrScannerPage(
      title: title,
      hint: hint,
      parse: parse,
    ),
  ),
);

class EvdeyimQrScannerPage extends StatefulWidget {
  final String title;
  final String hint;
  final String? Function(String raw) parse;

  const EvdeyimQrScannerPage({
    super.key,
    required this.title,
    required this.hint,
    required this.parse,
  });

  @override
  State<EvdeyimQrScannerPage> createState() => _EvdeyimQrScannerPageState();
}

class _EvdeyimQrScannerPageState extends State<EvdeyimQrScannerPage>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
  );

  bool _handled = false;
  final ValueNotifier<bool> _showInvalidWarning = ValueNotifier<bool>(false);
  Timer? _invalidNoticeTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_controller.value.hasCameraPermission || _handled) {
      return;
    }
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_controller.value.isRunning && !_controller.value.isStarting) {
          unawaited(_controller.start().catchError((Object _) {}));
        }
      case AppLifecycleState.inactive:
        unawaited(_controller.stop().catchError((Object _) {}));
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _invalidNoticeTimer?.cancel();
    _showInvalidWarning.dispose();
    unawaited(_controller.dispose().catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _toggleTorch() async {
    try {
      await _controller.toggleTorch();
    } catch (_) {}
  }

  Future<void> _switchCamera() async {
    try {
      await _controller.switchCamera();
    } catch (_) {}
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled || !mounted) return;

    var sawReadableCode = false;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue ?? barcode.displayValue;
      if (raw == null || raw.trim().isEmpty) continue;
      sawReadableCode = true;
      final parsed = widget.parse(raw);
      if (parsed != null && parsed.isNotEmpty) {
        _handled = true;
        _invalidNoticeTimer?.cancel();
        unawaited(_controller.stop().catchError((Object _) {}));
        Navigator.of(context).pop<String>(parsed);
        return;
      }
    }

    if (sawReadableCode) {
      _invalidNoticeTimer?.cancel();
      _showInvalidWarning.value = true;
      _invalidNoticeTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) {
          _showInvalidWarning.value = false;
        }
      });
    }
  }

  Widget _buildError(BuildContext context, MobileScannerException error) {
    final (IconData icon, String heading, String body) = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied => (
        Icons.no_photography_outlined,
        'Kamera izni gerekli',
        'QR kod taramak için kamera iznine onay vermeniz gerekir. İsterseniz kodu elle de girebilirsiniz.',
      ),
      MobileScannerErrorCode.unsupported => (
        Icons.videocam_off_outlined,
        'Kamera desteklenmiyor',
        'Bu cihazda kamera ile QR kod tarama kullanılamıyor. Kodu elle girebilirsiniz.',
      ),
      _ => (
        Icons.videocam_off_outlined,
        'Kamera açılamadı',
        'Kamera başlatılırken bir sorun oluştu. Tekrar deneyebilir veya kodu elle girebilirsiniz.',
      ),
    };

    return ColoredBox(
      color: const Color(0xff0f172a),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _scannerAccent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _scannerAccent.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Icon(icon, size: 36, color: const Color(0xff5eead4)),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    heading,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _scannerAccent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('Geri dön'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) => const ColoredBox(
    color: Color(0xff0f172a),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: _scannerAccent),
          SizedBox(height: 12),
          Text(
            'Kamera hazırlanıyor…',
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ],
      ),
    ),
  );

  Widget _buildOverlay(BuildContext context, BoxConstraints constraints) {
    final size = constraints.biggest;
    final maxAllowed = (size.shortestSide - 32).clamp(80.0, 260.0);
    final boxSide = (size.shortestSide * 0.66).clamp(80.0, maxAllowed);
    final verticalOffset = size.height > 420 ? -24.0 : 0.0;
    final cutoutRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2 + verticalOffset),
      width: boxSide,
      height: boxSide,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CustomPaint(
            painter: _ScannerOverlayPainter(
              cutoutRect: cutoutRect,
              borderColor: _scannerAccent,
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: _showInvalidWarning,
                      builder: (context, showWarning, _) {
                        if (!showWarning) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xff7f1d1d,
                              ).withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(
                                  0xfffca5a5,
                                ).withValues(alpha: 0.6),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: Color(0xfffecaca),
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Geçerli bir Para Defteri QR kodu algılanmadı.',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Text(
                        widget.hint,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      title: Text(widget.title),
      backgroundColor: const Color(0xff0f172a),
      foregroundColor: Colors.white,
      actions: [
        ValueListenableBuilder<MobileScannerState>(
          valueListenable: _controller,
          builder: (context, state, _) {
            final canTorch =
                state.isInitialized &&
                state.isRunning &&
                state.error == null &&
                state.torchState != TorchState.unavailable;
            final torchIcon = switch (state.torchState) {
              TorchState.on => Icons.flash_on_rounded,
              TorchState.auto => Icons.flash_auto_rounded,
              TorchState.off || TorchState.unavailable =>
                Icons.flash_off_rounded,
            };
            final canSwitch =
                state.isInitialized &&
                state.isRunning &&
                state.error == null &&
                (state.availableCameras == null ||
                    state.availableCameras! >= 2);
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: state.torchState == TorchState.on
                      ? 'Feneri kapat'
                      : 'Feneri aç',
                  onPressed: canTorch ? _toggleTorch : null,
                  icon: Icon(torchIcon),
                ),
                IconButton(
                  tooltip: 'Kamerayı çevir',
                  onPressed: canSwitch ? _switchCamera : null,
                  icon: const Icon(Icons.cameraswitch_rounded),
                ),
              ],
            );
          },
        ),
      ],
    ),
    body: MobileScanner(
      controller: _controller,
      onDetect: _onDetect,
      errorBuilder: _buildError,
      placeholderBuilder: _buildPlaceholder,
      overlayBuilder: _buildOverlay,
    ),
  );
}

class _ScannerOverlayPainter extends CustomPainter {
  final Rect cutoutRect;
  final Color borderColor;

  const _ScannerOverlayPainter({
    required this.cutoutRect,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final radius = const Radius.circular(14);
    final rrect = RRect.fromRectAndRadius(cutoutRect, radius);

    final scrimPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.56),
    );

    canvas.drawRRect(
      rrect,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_ScannerOverlayPainter oldDelegate) =>
      oldDelegate.cutoutRect != cutoutRect ||
      oldDelegate.borderColor != borderColor;
}
