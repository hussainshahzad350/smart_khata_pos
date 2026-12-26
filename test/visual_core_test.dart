import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/app/design.dart';

void main() {
  test('whole rupees round in integer paisa', () {
    expect(roundedRupees(149), 100);
    expect(roundedRupees(150), 200);
    expect(roundedRupees(-150), -200);
  });

  testWidgets(
    'activity row and date band use exact dimensions and signed money',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: ActivityCard(
                children: [
                  const DateBand('Today'),
                  ActivityRow(
                    type: 'SALE',
                    title: 'Cable',
                    subtitle: 'Sale · 8:56 PM',
                    icon: Icons.shopping_bag,
                    amount: 140000,
                    onTap: () {},
                  ),
                  ActivityRow(
                    type: 'PURCHASE',
                    title: 'Mouse',
                    subtitle: 'Purchase · 9:00 PM',
                    icon: Icons.download,
                    amount: -180000,
                    onTap: () {},
                    last: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(t.getSize(find.byType(DateBand)).height, 28);
      expect(t.getSize(find.byType(ActivityRow).first).height, 56);
      expect(find.text('PKR +1,400'), findsOneWidget);
      expect(find.text('PKR −1,800'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'cancelled ActivityRow formats subtitle with middle dot and merges semantics',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityRow(
              type: 'SALE',
              title: 'Cable',
              subtitle: 'Sale · 8:56 PM',
              icon: Icons.shopping_bag,
              amount: 140000,
              cancelled: true,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(find.text('Cancelled · Sale · 8:56 PM'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ActivityRow),
          matching: find.byType(MergeSemantics),
        ),
        findsOneWidget,
      );
    },
  );
}
