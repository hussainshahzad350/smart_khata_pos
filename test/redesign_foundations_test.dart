import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/redesign_widgets.dart';
import 'package:smart_khata_app/core/finance.dart';

void main() {
  test('money is exact paisa, grouped, and omits zero fractions', () {
    expect(money(125000), 'PKR 1,250');
    expect(money(98388), 'PKR 983.88');
    expect(money(-101), 'PKR -1.01');
    expect(editableMoney('1,250.10'), 125010);
  });
  test('English plural forms', () {
    expect(RedesignStrings.pieces(1), '1 piece');
    expect(RedesignStrings.pieces(2), '2 pieces');
    expect(RedesignStrings.items(1), '1 item');
    expect(RedesignStrings.items(0), '0 items');
  });
  test(
    'input groups digits, retains partial decimals, rejects extra decimals',
    () {
      const formatter = MoneyInputFormatter();
      const old = TextEditingValue(text: '');
      final grouped = formatter.formatEditUpdate(
        old,
        const TextEditingValue(
          text: '1250.',
          selection: TextSelection.collapsed(offset: 5),
        ),
      );
      expect(grouped.text, '1,250.');
      expect(grouped.selection.baseOffset, 6);
      expect(
        formatter.formatEditUpdate(
          grouped,
          const TextEditingValue(text: '1,250.123'),
        ),
        grouped,
      );
    },
  );
}
