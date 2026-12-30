import 'package:flutter/services.dart';

import 'phone.dart';

/// A single contact returned by Android's `ACTION_PICK` system picker.
class PickedContact {
  const PickedContact({required this.name, required this.phone});

  final String name;
  final String phone;
}

/// Thin wrapper over `smart_khata/contact_picker` (zero `READ_CONTACTS` permission).
class ContactPickerService {
  const ContactPickerService({this.channel = defaultChannel});

  static const defaultChannel = MethodChannel('smart_khata/contact_picker');

  final MethodChannel channel;

  /// Opens the Android system contacts picker for a single phone entry.
  ///
  /// Returns `null` if the user cancels. Throws [PlatformException] with codes
  /// such as `MISSING_PHONE`, `UNAVAILABLE`, or `BUSY` when picking fails.
  Future<PickedContact?> pickContact() async {
    final result = await channel.invokeMapMethod<String, dynamic>(
      'pickContact',
    );
    if (result == null) return null;
    final phone = (result['phone'] as String?)?.trim() ?? '';
    if (phone.isEmpty) {
      throw PlatformException(
        code: 'MISSING_PHONE',
        message: 'Selected contact has no phone number.',
      );
    }
    return PickedContact(
      name: (result['name'] as String?)?.trim() ?? '',
      phone: phone,
    );
  }
}

/// Thin wrapper over `smart_khata/receipt_share` to launch `https://wa.me` chats.
class WhatsAppLauncher {
  const WhatsAppLauncher({this.channel = defaultChannel});

  static const defaultChannel = MethodChannel('smart_khata/receipt_share');

  final MethodChannel channel;

  /// Opens a pre-filled WhatsApp chat using [normalizedDigits] and [message].
  ///
  /// Returns `true` if Android launched a handler, or `false` if WhatsApp / no
  /// handler is available on the device.
  Future<bool> openWhatsAppChat(String normalizedDigits, String message) async {
    final uri = buildWhatsAppUriFromDigits(normalizedDigits, message: message);
    try {
      return await channel.invokeMethod<bool>('openWhatsApp', {
            'url': uri.toString(),
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }
}
