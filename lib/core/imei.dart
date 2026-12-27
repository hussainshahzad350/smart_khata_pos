/// Pure Dart IMEI domain types, Mod-10 Luhn validation, and pair/batch guards.
library;

/// How a product's stock is tracked in the inventory ledger.
enum TrackingMode {
  quantity('QUANTITY', 'Quantity'),
  imei('IMEI', 'IMEI');

  const TrackingMode(this.sqlValue, this.label);

  final String sqlValue;
  final String label;

  static TrackingMode fromSql(String value) => switch (value) {
    'QUANTITY' => TrackingMode.quantity,
    'IMEI' => TrackingMode.imei,
    _ => throw ArgumentError('Unknown tracking mode: $value'),
  };

  static TrackingMode tryFromSql(String? value) =>
      value == 'IMEI' ? TrackingMode.imei : TrackingMode.quantity;
}

/// Physical condition of an IMEI-tracked mobile unit.
enum ImeiCondition {
  boxPack('BOX_PACK', 'Box Pack'),
  used('USED', 'Used');

  const ImeiCondition(this.sqlValue, this.label);

  final String sqlValue;
  final String label;

  static ImeiCondition fromSql(String value) => switch (value) {
    'BOX_PACK' => ImeiCondition.boxPack,
    'USED' => ImeiCondition.used,
    _ => throw ArgumentError('Unknown IMEI condition: $value'),
  };
}

/// PTA compliance status (applicable only to Used devices).
enum PtaStatus {
  pta('PTA', 'PTA'),
  nonPta('NON_PTA', 'Non-PTA'),
  jv('JV', 'JV'),
  patch('PATCH', 'Patch');

  const PtaStatus(this.sqlValue, this.label);

  final String sqlValue;
  final String label;

  static PtaStatus fromSql(String value) => switch (value) {
    'PTA' => PtaStatus.pta,
    'NON_PTA' => PtaStatus.nonPta,
    'JV' => PtaStatus.jv,
    'PATCH' => PtaStatus.patch,
    _ => throw ArgumentError('Unknown PTA status: $value'),
  };

  static PtaStatus? tryFromSql(String? value) =>
      value == null ? null : fromSql(value);
}

/// Lifecycle state of a serialized IMEI unit in `imei_units`.
enum ImeiUnitStatus {
  inStock('IN_STOCK', 'In stock'),
  sold('SOLD', 'Sold'),
  lost('LOST', 'Lost'),
  returned('RETURNED', 'Returned');

  const ImeiUnitStatus(this.sqlValue, this.label);

  final String sqlValue;
  final String label;

  static ImeiUnitStatus fromSql(String value) => switch (value) {
    'IN_STOCK' => ImeiUnitStatus.inStock,
    'SOLD' => ImeiUnitStatus.sold,
    'LOST' => ImeiUnitStatus.lost,
    'RETURNED' => ImeiUnitStatus.returned,
    _ => throw ArgumentError('Unknown IMEI unit status: $value'),
  };
}

/// Raised when a Used phone's IMEI fails the Mod-10 Luhn check and
/// [ImeiUnitInput.allowLuhnOverride] has not been explicitly confirmed.
class ImeiLuhnWarning implements Exception {
  const ImeiLuhnWarning(this.invalidImeis);

  final List<String> invalidImeis;

  @override
  String toString() =>
      'IMEI checksum warning for Used device: ${invalidImeis.join(', ')}';
}

/// Input payload for adding a serialized IMEI unit into stock.
class ImeiUnitInput {
  const ImeiUnitInput({
    required this.imei1,
    this.imei2,
    this.condition = ImeiCondition.boxPack,
    this.ptaStatus,
    this.notes,
    this.allowLuhnOverride = false,
  });

  final String imei1;
  final String? imei2;
  final ImeiCondition condition;
  final PtaStatus? ptaStatus;
  final String? notes;
  final bool allowLuhnOverride;

  ImeiUnitInput copyWith({
    String? imei1,
    String? imei2,
    bool clearImei2 = false,
    ImeiCondition? condition,
    PtaStatus? ptaStatus,
    bool clearPtaStatus = false,
    String? notes,
    bool clearNotes = false,
    bool? allowLuhnOverride,
  }) => ImeiUnitInput(
    imei1: imei1 ?? this.imei1,
    imei2: clearImei2 ? null : (imei2 ?? this.imei2),
    condition: condition ?? this.condition,
    ptaStatus: clearPtaStatus ? null : (ptaStatus ?? this.ptaStatus),
    notes: clearNotes ? null : (notes ?? this.notes),
    allowLuhnOverride: allowLuhnOverride ?? this.allowLuhnOverride,
  );
}

final _whitespaceAndHyphens = RegExp(r'[\s-]+');
final _fifteenAsciiDigits = RegExp(r'^[0-9]{15}$');
final _fourteenAsciiDigits = RegExp(r'^[0-9]{14}$');

/// Removes spaces, hyphens, and whitespace from raw IMEI input.
String normalizeImei(String raw) => raw.replaceAll(_whitespaceAndHyphens, '');

/// Returns true iff [value] is exactly 15 ASCII digits (0-9).
bool isValidImeiDigits(String value) => _fifteenAsciiDigits.hasMatch(value);

/// Validates the Mod-10 Luhn checksum over a 15-digit ASCII IMEI.
bool isValidLuhn(String value) {
  if (!isValidImeiDigits(value)) return false;
  var sum = 0;
  for (var i = 0; i < 15; i++) {
    var digit = value.codeUnitAt(i) - 48;
    // For a 15-digit IMEI, double every second digit from the right (odd indices 1,3,...,13).
    if (i.isOdd) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
  }
  return sum % 10 == 0;
}

/// Computes the 15th Mod-10 Luhn check digit for a 14-digit IMEI prefix.
int luhnCheckDigit(String first14Digits) {
  if (!_fourteenAsciiDigits.hasMatch(first14Digits)) {
    throw ArgumentError('Expected exactly 14 ASCII digits.');
  }
  var sum = 0;
  for (var i = 0; i < 14; i++) {
    var digit = first14Digits.codeUnitAt(i) - 48;
    if (i.isOdd) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
  }
  return (10 - (sum % 10)) % 10;
}

/// Builds a valid 15-digit IMEI by appending the Luhn check digit to 14 digits.
String buildImeiWithLuhn(String first14Digits) =>
    '$first14Digits${luhnCheckDigit(first14Digits)}';

/// Non-throwing inspection helper for scanner and manual-entry UI feedback.
({String normalized, bool validDigits, bool validLuhn}) inspectImei(
  String raw,
) {
  final normalized = normalizeImei(raw);
  final validDigits = isValidImeiDigits(normalized);
  return (
    normalized: normalized,
    validDigits: validDigits,
    validLuhn: validDigits && isValidLuhn(normalized),
  );
}

/// Validates and normalizes one [ImeiUnitInput].
///
/// - `imei1` must be 15 ASCII digits after stripping spaces/hyphens.
/// - Optional `imei2`, if non-empty, must be 15 ASCII digits and distinct from `imei1`.
/// - `ptaStatus` is only permitted when `condition == ImeiCondition.used`.
/// - Luhn failure is a hard block (`ArgumentError`) on `Box Pack` regardless of
///   `allowLuhnOverride`, and raises [ImeiLuhnWarning] on `Used` unless
///   `allowLuhnOverride` is `true`.
ImeiUnitInput validateImeiInput(ImeiUnitInput input) {
  final checked = _validateHardRules(input);
  if (checked.warnImeis.isNotEmpty) {
    throw ImeiLuhnWarning(List.unmodifiable(checked.warnImeis));
  }
  return checked.normalized;
}

/// Validates a batch of [ImeiUnitInput] entries, checking all hard rules and
/// cross-column (`imei1` vs `imei2`) uniqueness across the entire batch before
/// raising any [ImeiLuhnWarning] for Used units.
List<ImeiUnitInput> validateImeiBatch(List<ImeiUnitInput> inputs) {
  final normalizedList = <ImeiUnitInput>[];
  final seenImeis = <String>{};
  final warnImeis = <String>[];

  for (final input in inputs) {
    final checked = _validateHardRules(input);
    final unit = checked.normalized;
    if (!seenImeis.add(unit.imei1)) {
      throw ArgumentError('Duplicate IMEI in entry: ${unit.imei1}.');
    }
    if (unit.imei2 != null && !seenImeis.add(unit.imei2!)) {
      throw ArgumentError('Duplicate IMEI in entry: ${unit.imei2}.');
    }
    warnImeis.addAll(checked.warnImeis);
    normalizedList.add(unit);
  }

  if (warnImeis.isNotEmpty) {
    throw ImeiLuhnWarning(List.unmodifiable(warnImeis));
  }
  return normalizedList;
}

({ImeiUnitInput normalized, List<String> warnImeis}) _validateHardRules(
  ImeiUnitInput input,
) {
  final n1 = normalizeImei(input.imei1);
  if (!isValidImeiDigits(n1)) {
    throw ArgumentError('IMEI 1 must be exactly 15 digits.');
  }

  final raw2 = input.imei2;
  final cleaned2 = raw2 == null ? '' : normalizeImei(raw2);
  final n2 = cleaned2.isEmpty ? null : cleaned2;
  if (n2 != null) {
    if (!isValidImeiDigits(n2)) {
      throw ArgumentError('IMEI 2 must be exactly 15 digits.');
    }
    if (n2 == n1) {
      throw ArgumentError('IMEI 2 must be different from IMEI 1.');
    }
  }

  if (input.condition == ImeiCondition.boxPack && input.ptaStatus != null) {
    throw ArgumentError('PTA status is only allowed for Used phones.');
  }

  final invalidLuhn = <String>[
    if (!isValidLuhn(n1)) n1,
    if (n2 != null && !isValidLuhn(n2)) n2,
  ];
  final warnImeis = <String>[];
  if (invalidLuhn.isNotEmpty) {
    if (input.condition == ImeiCondition.boxPack) {
      throw ArgumentError(
        'Invalid IMEI checksum for Box Pack device: ${invalidLuhn.join(', ')}.',
      );
    }
    if (!input.allowLuhnOverride) {
      warnImeis.addAll(invalidLuhn);
    }
  }

  final trimmedNotes = input.notes?.trim();
  return (
    normalized: ImeiUnitInput(
      imei1: n1,
      imei2: n2,
      condition: input.condition,
      ptaStatus: input.ptaStatus,
      notes: (trimmedNotes == null || trimmedNotes.isEmpty)
          ? null
          : trimmedNotes,
      allowLuhnOverride: input.allowLuhnOverride,
    ),
    warnImeis: warnImeis,
  );
}
