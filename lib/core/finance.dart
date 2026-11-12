/// Parses PKR directly into integer paisa.
int parseMoney(String input) {
  final value = input.trim();
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value)) {
    throw const FormatException(
      'Use a nonnegative amount with up to two decimals.',
    );
  }
  final parts = value.split('.');
  return checked(
    BigInt.parse(parts[0]) * BigInt.from(100) +
        BigInt.parse(parts.length == 1 ? '0' : parts[1].padRight(2, '0')),
  );
}

/// Checks the SQLite signed integer limit before conversion.
int checked(BigInt value) {
  if (value < BigInt.zero || value > BigInt.parse('9223372036854775807')) {
    throw const FormatException('Amount is outside the supported range.');
  }
  return value.toInt();
}

/// Checks signed report amounts before converting to a SQLite integer.
int checkedSigned(BigInt value) {
  if (value < BigInt.parse('-9223372036854775808') ||
      value > BigInt.parse('9223372036854775807')) {
    throw const FormatException('Amount is outside the supported range.');
  }
  return value.toInt();
}

/// Formats paisa without floating point.
String money(int value) {
  final magnitude = BigInt.from(value).abs();
  final hundred = BigInt.from(100);
  final whole = (magnitude ~/ hundred).toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (match) => '${match[1]},',
  );
  final fraction = (magnitude % hundred).toString().padLeft(2, '0');
  return 'PKR ${value < 0 ? '-' : ''}$whole${fraction == '00' ? '' : '.$fraction'}';
}

/// Allocates weighted average cost with half-up rounding and exact depletion.
int stockCost(int value, int quantity, int sold) {
  if (value < 0 || quantity <= 0 || sold <= 0 || sold > quantity) {
    throw ArgumentError('Invalid stock allocation.');
  }
  final n = BigInt.from(value) * BigInt.from(sold);
  final d = BigInt.from(quantity);
  return checked((n * BigInt.two + d) ~/ (d * BigInt.two));
}

/// Allocates freight by line value, resolving ties in selection order.
List<int> allocateFreight(List<int> costs, int freight) {
  if (costs.isEmpty || costs.any((c) => c <= 0) || freight < 0) {
    throw ArgumentError('Positive costs and nonnegative freight required.');
  }
  final total = costs.fold<BigInt>(BigInt.zero, (a, b) => a + BigInt.from(b));
  final numerators = costs
      .map((c) => BigInt.from(c) * BigInt.from(freight))
      .toList();
  final result = numerators.map((n) => (n ~/ total).toInt()).toList();
  final order = List.generate(costs.length, (i) => i)
    ..sort((a, b) {
      final c = (numerators[b] % total).compareTo(numerators[a] % total);
      return c == 0 ? a.compareTo(b) : c;
    });
  final remaining = freight - result.fold(0, (a, b) => a + b);
  for (var i = 0; i < remaining; i++) {
    result[order[i]]++;
  }
  return result;
}
