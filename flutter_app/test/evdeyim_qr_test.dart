import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:para_defteri_flutter/app.dart';
import 'package:para_defteri_flutter/evdeyim_qr.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  TextEditingValue format(String oldText, String newText, {int? cursor}) {
    const formatter = InviteCodeInputFormatter();
    return formatter.formatEditUpdate(
      TextEditingValue(
        text: oldText,
        selection: TextSelection.collapsed(offset: oldText.length),
      ),
      TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: cursor ?? newText.length),
      ),
    );
  }

  group('InviteCodeInputFormatter', () {
    test('inserts hyphen automatically after 4th character and formats 8 chars', () {
      var val = format('', 'a');
      expect(val.text, 'A');
      expect(val.selection.baseOffset, 1);

      val = format('ABC', 'ABCd');
      expect(val.text, 'ABCD-');
      expect(val.selection.baseOffset, 5);

      val = format('ABCD-', 'ABCD-e');
      expect(val.text, 'ABCD-E');
      expect(val.selection.baseOffset, 6);

      val = format('ABCD-EFG', 'ABCD-EFGh');
      expect(val.text, 'ABCD-EFGH');
      expect(val.selection.baseOffset, 9);
    });

    test('truncates 9th and subsequent characters cleanly', () {
      final typed = format('ABCD-EFGH', 'ABCD-EFGHX');
      expect(typed.text, 'ABCD-EFGH');
      expect(typed.selection.baseOffset, 9);

      final pasted = format('', 'abcdefghijkl');
      expect(pasted.text, 'ABCD-EFGH');
      expect(pasted.selection.baseOffset, 9);
    });

    test('uppercases lowercase letters and strips invalid characters', () {
      final cleaned = format('', 'a b!@#c\$d%e^f&g*h_?');
      expect(cleaned.text, 'ABCD-EFGH');
      expect(cleaned.selection.baseOffset, 9);

      final partial = format('', 'ab!12');
      expect(partial.text, 'AB12-');
      expect(partial.selection.baseOffset, 5);
    });

    test('allows backspace from ABCD- to ABCD and then ABC without locking', () {
      final step1 = format('ABCD-', 'ABCD');
      expect(step1.text, 'ABCD');
      expect(step1.selection.baseOffset, 4);

      final step2 = format('ABCD', 'ABC');
      expect(step2.text, 'ABC');
      expect(step2.selection.baseOffset, 3);

      // Deleting the 5th char keeps ABCD-, then another backspace removes '-'.
      final fromFive = format('ABCD-E', 'ABCD-');
      expect(fromFive.text, 'ABCD-');
      expect(fromFive.selection.baseOffset, 5);

      final afterDash = format('ABCD-', 'ABCD');
      expect(afterDash.text, 'ABCD');
      expect(afterDash.selection.baseOffset, 4);
    });

    test('extracts and normalizes pasted paradefteri://invite/ URIs', () {
      final uri = format('', 'paradefteri://invite/nbvl-qqhv');
      expect(uri.text, 'NBVL-QQHV');
      expect(uri.selection.baseOffset, 9);

      final noHyphenUri = format('', '  PARADEFTERI://INVITE/nbvlqqhv  ');
      expect(noHyphenUri.text, 'NBVL-QQHV');
      expect(noHyphenUri.selection.baseOffset, 9);

      final wrappedText = format(
        '',
        'Gruba katıl: paradefteri://invite/nbvl-qqhv hemen!',
      );
      expect(wrappedText.text, 'NBVL-QQHV');
      expect(wrappedText.selection.baseOffset, 9);
    });

    test('preserves cursor position on middle insertion', () {
      final edited = format('AB-CD', 'ABXCD', cursor: 3);
      expect(edited.text, 'ABXC-D');
      expect(edited.selection.baseOffset, 3);
    });
  });

  group('EvdeyimQrCodec', () {
    test('encodeGroupInvite and parseGroupInvite accept valid invites and reject user QR / PD- codes', () {
      expect(
        EvdeyimQrCodec.encodeGroupInvite('nbvlqqhv'),
        'paradefteri://invite/NBVL-QQHV',
      );
      expect(
        EvdeyimQrCodec.encodeGroupInvite('nbvl-qqhv'),
        'paradefteri://invite/NBVL-QQHV',
      );

      expect(
        EvdeyimQrCodec.parseGroupInvite('paradefteri://invite/nbvl-qqhv'),
        'NBVL-QQHV',
      );
      expect(
        EvdeyimQrCodec.parseGroupInvite('paradefteri://invite/nbvlqqhv'),
        'NBVL-QQHV',
      );
      expect(EvdeyimQrCodec.parseGroupInvite('  nbvl-qqhv  '), 'NBVL-QQHV');
      expect(EvdeyimQrCodec.parseGroupInvite('nbvlqqhv'), 'NBVL-QQHV');

      // Must reject user QR codes and PD- prefixed user codes.
      expect(
        EvdeyimQrCodec.parseGroupInvite('paradefteri://user/PD-AHMET1'),
        isNull,
      );
      expect(EvdeyimQrCodec.parseGroupInvite('PD-AHMET1'), isNull);
      expect(EvdeyimQrCodec.parseGroupInvite('pd-ahmet1'), isNull);
      expect(EvdeyimQrCodec.parseGroupInvite('PDAHMET1'), isNull);

      // Must reject malformed URIs and non-invite strings.
      expect(
        EvdeyimQrCodec.parseGroupInvite('https://example.com/invite/NBVL-QQHV'),
        isNull,
      );
      expect(
        EvdeyimQrCodec.parseGroupInvite('paradefteri://invite/NBVL-QQHV/extra'),
        isNull,
      );
      expect(EvdeyimQrCodec.parseGroupInvite('ABC-123'), isNull);
      expect(EvdeyimQrCodec.parseGroupInvite(''), isNull);
    });

    test('encodeUserCode and parseUserIdentifier accept user QR, PD codes and emails while rejecting invite QR', () {
      expect(
        EvdeyimQrCodec.encodeUserCode('pd-ahmet1'),
        'paradefteri://user/PD-AHMET1',
      );
      expect(
        EvdeyimQrCodec.encodeUserCode('pdahmet1'),
        'paradefteri://user/PD-AHMET1',
      );

      expect(
        EvdeyimQrCodec.parseUserIdentifier('paradefteri://user/PD-AHMET1'),
        'PD-AHMET1',
      );
      expect(
        EvdeyimQrCodec.parseUserIdentifier('paradefteri://user/pdahmet1'),
        'PD-AHMET1',
      );
      expect(EvdeyimQrCodec.parseUserIdentifier('PD-1234AB'), 'PD-1234AB');
      expect(EvdeyimQrCodec.parseUserIdentifier('pd1234ab'), 'PD-1234AB');
      expect(
        EvdeyimQrCodec.parseUserIdentifier('  User.Name@Example.COM  '),
        'user.name@example.com',
      );
      expect(
        EvdeyimQrCodec.parseUserIdentifier(
          'paradefteri://user/User@Example.COM',
        ),
        'user@example.com',
      );

      // Must reject invite QR codes and raw invite codes.
      expect(
        EvdeyimQrCodec.parseUserIdentifier('paradefteri://invite/NBVL-QQHV'),
        isNull,
      );
      expect(EvdeyimQrCodec.parseUserIdentifier('NBVL-QQHV'), isNull);
      expect(EvdeyimQrCodec.parseUserIdentifier(''), isNull);
      expect(EvdeyimQrCodec.parseUserIdentifier('.bad@example.com'), isNull);
      expect(EvdeyimQrCodec.parseUserIdentifier('bad..mail@example.com'), isNull);
      expect(EvdeyimQrCodec.parseUserIdentifier('not-an-email@localhost'), isNull);
    });
  });

  group('showEvdeyimQrDialog', () {
    testWidgets(
      'renders without overflow in both dark and light themes at 360px and 1.3x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final clipboardLog = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>?;
            if (args?['text'] is String) {
              clipboardLog.add(args!['text'] as String);
            }
          }
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        final capturedErrors = <FlutterErrorDetails>[];
        final previousOnError = FlutterError.onError;
        FlutterError.onError = capturedErrors.add;
        try {
          for (final entry in [
            ('dark', darkTheme()),
            ('light', lightTheme()),
          ]) {
            await tester.pumpWidget(
              MaterialApp(
                key: ValueKey('qr-dialog-${entry.$1}'),
                theme: entry.$2,
                locale: const Locale('tr'),
                supportedLocales: const [Locale('tr')],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: Scaffold(
                  body: Builder(
                    builder: (context) => Center(
                      child: FilledButton(
                        onPressed: () => showEvdeyimQrDialog(
                          context,
                          title: 'Grup davet QR kodu',
                          subtitle: 'İstanbul Hafta Sonu Yemek Grubu',
                          qrData: EvdeyimQrCodec.encodeGroupInvite('NBVL-QQHV'),
                          displayCode: 'NBVL-QQHV',
                          extraCaption: 'Son geçerlilik: 03/01/2027 12:00',
                        ),
                        child: const Text('QR Göster'),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            await tester.tap(find.text('QR Göster'));
            await tester.pumpAndSettle();

            expect(find.text('Grup davet QR kodu'), findsOneWidget);
            expect(find.text('İstanbul Hafta Sonu Yemek Grubu'), findsOneWidget);
            expect(find.text('NBVL-QQHV'), findsOneWidget);
            expect(
              find.text('Son geçerlilik: 03/01/2027 12:00'),
              findsOneWidget,
            );

            final qrFinder = find.byType(QrImageView);
            expect(qrFinder, findsOneWidget);
            final qrRect = tester.getRect(qrFinder);
            expect(qrRect.width, greaterThanOrEqualTo(140));
            expect(qrRect.height, greaterThanOrEqualTo(140));
            expect(qrRect.left, greaterThanOrEqualTo(0));
            expect(qrRect.right, lessThanOrEqualTo(360));

            await tester.tap(find.text('Kopyala'));
            await tester.pumpAndSettle();
            expect(clipboardLog.last, 'NBVL-QQHV');
            expect(find.text('Kod kopyalandı.'), findsOneWidget);

            await tester.tap(find.text('Kapat'));
            await tester.pumpAndSettle();
            expect(find.byType(QrImageView), findsNothing);
            expect(tester.takeException(), isNull);
          }
        } finally {
          FlutterError.onError = previousOnError;
        }

        expect(capturedErrors, isEmpty);
      },
    );
  });
}
