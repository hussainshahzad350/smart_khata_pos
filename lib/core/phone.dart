/// Normalizes Pakistani and international phone numbers for WhatsApp `wa.me` links.
///
/// Pakistani examples:
/// - `0300-1234567`, `0300 1234567`, `03001234567` -> `923001234567`
/// - `+923001234567`, `00923001234567`, `923001234567` -> `923001234567`
/// - `3001234567` -> `923001234567`
/// - `+92 0300 1234567` -> `923001234567`
///
/// Other valid international numbers prefixed with `+` or `00` are returned as
/// digits only (8 to 15 digits, without leading zeros).
///
/// Returns `null` for blank, malformed, or too-short inputs.
String? normalizePhoneForWhatsApp(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  // Reject unexpected characters early (only digits, +, spaces, dashes, parens, dots allowed).
  if (!RegExp(r'^[+0-9\s().-]+$').hasMatch(trimmed)) {
    return null;
  }

  final compact = trimmed.replaceAll(RegExp(r'[\s().-]+'), '');
  if (compact.isEmpty) return null;

  final bool hasInternationalPrefix;
  final String digits;
  if (compact.startsWith('+')) {
    hasInternationalPrefix = true;
    digits = compact.substring(1);
  } else if (compact.startsWith('00')) {
    hasInternationalPrefix = true;
    digits = compact.substring(2);
  } else {
    hasInternationalPrefix = false;
    digits = compact;
  }

  // Ensure no extra '+' signs remain and digits are ASCII 0-9 only.
  if (!RegExp(r'^[0-9]+$').hasMatch(digits)) {
    return null;
  }

  if (hasInternationalPrefix) {
    if (digits.startsWith('0')) return null;
    if (digits.startsWith('92')) {
      // Tolerate the common "+92 0300..." typo.
      if (RegExp(r'^9203\d{9}$').hasMatch(digits)) {
        return '92${digits.substring(3)}';
      }
      // Valid Pakistani mobile (12 digits) or landline (11–13 digits).
      if (digits.length >= 11 && digits.length <= 13) {
        return digits;
      }
      return null;
    }
    // Non-PK international E.164 range (conservative lower bound of 8 digits).
    if (digits.length >= 8 && digits.length <= 15) {
      return digits;
    }
    return null;
  }

  // No '+' or '00' prefix: apply Pakistani formats strictly.
  if (RegExp(r'^9203\d{9}$').hasMatch(digits)) {
    return '92${digits.substring(3)}';
  }
  if (RegExp(r'^923\d{9}$').hasMatch(digits)) {
    return digits;
  }
  if (RegExp(r'^92[1-9]\d{8,9}$').hasMatch(digits)) {
    return digits;
  }
  if (RegExp(r'^03\d{9}$').hasMatch(digits)) {
    return '92${digits.substring(1)}';
  }
  if (RegExp(r'^3\d{9}$').hasMatch(digits)) {
    return '92$digits';
  }
  if (RegExp(r'^0[1-9]\d{8,9}$').hasMatch(digits)) {
    return '92${digits.substring(1)}';
  }
  return null;
}

/// Builds a `https://wa.me/<digits>` URI from already-normalized digits.
///
/// Throws [ArgumentError] if [normalizedDigits] is not 8–15 ASCII digits
/// starting with a non-zero digit.
Uri buildWhatsAppUriFromDigits(String normalizedDigits, {String? message}) {
  if (!RegExp(r'^[1-9]\d{7,14}$').hasMatch(normalizedDigits)) {
    throw ArgumentError.value(
      normalizedDigits,
      'normalizedDigits',
      'Expected 8 to 15 normalized digits without leading + or 0.',
    );
  }
  final trimmed = message?.trim();
  if (trimmed == null || trimmed.isEmpty) {
    return Uri.parse('https://wa.me/$normalizedDigits');
  }
  final encoded = Uri.encodeComponent(trimmed);
  return Uri.parse('https://wa.me/$normalizedDigits?text=$encoded');
}

/// Normalizes [rawPhone] and returns a `wa.me` URI, or `null` if invalid.
Uri? buildWhatsAppUri(String? rawPhone, {String? message}) {
  final digits = normalizePhoneForWhatsApp(rawPhone);
  if (digits == null) return null;
  return buildWhatsAppUriFromDigits(digits, message: message);
}
