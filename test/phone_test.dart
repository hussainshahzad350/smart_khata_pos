import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/core/contact_and_whatsapp.dart';
import 'package:smart_khata_app/core/phone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('normalizePhoneForWhatsApp', () {
    test('normalizes Pakistani mobile formats to 923xxxxxxxxx', () {
      const cases = [
        '0300-1234567',
        '0300 1234567',
        '03001234567',
        '+923001234567',
        '+92 300 123 4567',
        '+92 (300) 123-4567',
        '00923001234567',
        '0092 300-1234567',
        '923001234567',
        '3001234567',
        '+92 0300 1234567',
        '9203001234567',
        '  0300.123.4567  ',
      ];
      for (final raw in cases) {
        expect(
          normalizePhoneForWhatsApp(raw),
          '923001234567',
          reason: 'Expected "$raw" to normalize to 923001234567',
        );
      }
    });

    test('normalizes Pakistani landline formats', () {
      expect(normalizePhoneForWhatsApp('042-12345678'), '924212345678');
      expect(normalizePhoneForWhatsApp('0421234567'), '92421234567');
      expect(normalizePhoneForWhatsApp('+92 42 12345678'), '924212345678');
    });

    test(
      'keeps valid non-PK international numbers with + or 00 as digits only',
      () {
        expect(normalizePhoneForWhatsApp('+44 7700 900123'), '447700900123');
        expect(normalizePhoneForWhatsApp('00971 50 123 4567'), '971501234567');
        expect(normalizePhoneForWhatsApp('+1 (415) 555-2671'), '14155552671');
      },
    );

    test('rejects blank, malformed, and too-short inputs', () {
      const invalid = [
        null,
        '',
        '   ',
        '---',
        'abc',
        '0300-12ab567',
        '12345',
        '030012345',
        '0300123456789',
        '++923001234567',
        '+1234',
        '+001234567890',
        '000123456789',
        '9999999999',
      ];
      for (final raw in invalid) {
        expect(
          normalizePhoneForWhatsApp(raw),
          isNull,
          reason: 'Expected "$raw" to return null',
        );
      }
    });
  });

  group('buildWhatsAppUri / buildWhatsAppUriFromDigits', () {
    test('builds plain wa.me URL when message is empty or omitted', () {
      expect(
        buildWhatsAppUri('0300 1234567').toString(),
        'https://wa.me/923001234567',
      );
      expect(
        buildWhatsAppUri('0300-1234567', message: '   ').toString(),
        'https://wa.me/923001234567',
      );
      expect(buildWhatsAppUri('bad'), isNull);
    });

    test(
      'URL-encodes English, PKR amounts, special characters, and Urdu text',
      () {
        const msg =
            'Assalam-o-Alaikum Ali, آپ کا بقایا PKR 12,500 ہے (S012 & S015). شکریہ!';
        final uri = buildWhatsAppUri('0300-1234567', message: msg)!;
        expect(uri.scheme, 'https');
        expect(uri.host, 'wa.me');
        expect(uri.path, '/923001234567');
        expect(uri.toString(), startsWith('https://wa.me/923001234567?text='));
        expect(uri.toString(), isNot(contains(' ')));
        expect(uri.toString(), contains('%26')); // '&' encoded
        expect(Uri.decodeComponent(uri.query.substring('text='.length)), msg);
      },
    );

    test(
      'buildWhatsAppUriFromDigits supports non-PK normalized digits and rejects invalid',
      () {
        final uri = buildWhatsAppUriFromDigits(
          '447700900123',
          message: 'Salam',
        );
        expect(uri.toString(), 'https://wa.me/447700900123?text=Salam');
        expect(
          () => buildWhatsAppUriFromDigits('03001234567'),
          throwsArgumentError,
        );
        expect(() => buildWhatsAppUriFromDigits('12345'), throwsArgumentError);
      },
    );
  });

  group('ContactPickerService and WhatsAppLauncher wrappers', () {
    const contactChannel = MethodChannel('smart_khata/contact_picker');
    const shareChannel = MethodChannel('smart_khata/receipt_share');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(contactChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, null);
    });

    test(
      'pickContact returns PickedContact, null on cancel, and throws on missing phone',
      () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const service = ContactPickerService();

        messenger.setMockMethodCallHandler(contactChannel, (call) async {
          expect(call.method, 'pickContact');
          return {'name': '  Ali  ', 'phone': ' 0300 1234567 '};
        });
        final picked = await service.pickContact();
        expect(picked?.name, 'Ali');
        expect(picked?.phone, '0300 1234567');

        messenger.setMockMethodCallHandler(contactChannel, (_) async => null);
        expect(await service.pickContact(), isNull);

        messenger.setMockMethodCallHandler(
          contactChannel,
          (_) async => {'name': 'No Number', 'phone': '   '},
        );
        await expectLater(
          service.pickContact(),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              'MISSING_PHONE',
            ),
          ),
        );
      },
    );

    test(
      'openWhatsAppChat sends encoded wa.me URL and handles unavailable handler',
      () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const launcher = WhatsAppLauncher();
        String? capturedUrl;

        messenger.setMockMethodCallHandler(shareChannel, (call) async {
          expect(call.method, 'openWhatsApp');
          capturedUrl = (call.arguments as Map)['url'] as String;
          return true;
        });
        expect(
          await launcher.openWhatsAppChat('923001234567', 'PKR 500 due'),
          isTrue,
        );
        expect(capturedUrl, 'https://wa.me/923001234567?text=PKR%20500%20due');

        messenger.setMockMethodCallHandler(shareChannel, (_) async => false);
        expect(
          await launcher.openWhatsAppChat('923001234567', 'PKR 500 due'),
          isFalse,
        );
      },
    );
  });
}
