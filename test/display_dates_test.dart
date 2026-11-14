import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_khata_app/core/display_dates.dart';
import 'package:smart_khata_app/app/ledger_view.dart';
import 'package:smart_khata_app/app/design.dart';
import 'package:smart_khata_app/app/customer_receipt.dart';
import 'package:smart_khata_app/app/redesign_models.dart';

void main() {
  test('readable calendar days and fixed Karachi midnight boundaries', () {
    expect(readableDate('2026-11-11'), '11 Nov 2026');
    expect(
      readableDate('2026-11-13', includeWeekday: true),
      'Fri, 13 Nov 2026',
    );
    expect(readableDate('2024-02-29'), '29 Feb 2024');
    expect(
      readableTimestamp(DateTime.parse('2026-11-11T18:59:00Z')),
      '11 Nov 2026 · 11:59 PM',
    );
    expect(
      readableTimestamp(DateTime.parse('2026-11-11T19:00:00Z')),
      '12 Nov 2026 · 12:00 AM',
    );
    expect(
      readableTimestamp(DateTime.parse('2026-11-11T14:00:00-05:00')),
      '12 Nov 2026 · 12:00 AM',
    );
    expect(
      readableTimestamp(DateTime.utc(2026, 12, 31, 19)),
      '1 Jan 2027 · 12:00 AM',
    );
    final now = DateTime.utc(2026, 11, 11, 19);
    expect(postingDayLabel('2026-11-12', now: now), 'Today');
    expect(postingDayLabel('2026-11-11', now: now), 'Yesterday');
    expect(postingDayLabel('2026-11-10', now: now), '10 Nov 2026');
  });
  testWidgets('receipt card, text and history summary use readable dates', (
    t,
  ) async {
    final data = ReceiptData(
      shop: 'Shop',
      number: 'S001',
      date: '2026-11-11',
      time: '3:42 PM',
      items: [],
      total: 0,
      cancelled: false,
    );
    expect(data.date, '2026-11-11');
    expect(data.text, contains('11 Nov 2026 · 3:42 PM'));
    expect(data.text, isNot(contains('2026-11-11')));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              ReceiptCard(data: data),
              HistoryCashSummary(
                amount: 0,
                range: DateTimeRange(
                  start: DateTime(2026, 11, 11),
                  end: DateTime(2026, 11, 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Receipt S001 · 11 Nov 2026, 3:42 PM'), findsOneWidget);
    expect(
      find.text('Cash change · 11 Nov 2026 – 12 Nov 2026'),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });
}
