import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import '../core/finance.dart';
import 'design.dart';

/// Read-only line costs or product movements from the committed ledger.
class LedgerDetailPage extends StatelessWidget {
  const LedgerDetailPage({
    super.key,
    required this.title,
    required this.load,
    this.product = false,
  });
  final String title;
  final Future<List<QueryRow>> Function() load;
  final bool product;
  @override
  Widget build(BuildContext context) => KhataScaffold(
    title: title,
    body: FutureBuilder<List<QueryRow>>(
      future: load(),
      builder: (c, s) {
        if (s.hasError) {
          return const Center(
            child: Text('Could not load records. Reopen to retry.'),
          );
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (s.data!.isEmpty) const Text('No stock movements yet.'),
            for (final row in s.data!)
              SurfaceCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  title: Text(
                    product
                        ? '${row.read<String>('type')} · ${row.read<String>('local_day')}'
                        : row.read<String>('name'),
                  ),
                  subtitle: Text(
                    product
                        ? '${row.read<int>('quantity_delta')} pieces · ${money(row.read<int>('value_delta_paisa'))} cost change'
                        : '${row.read<int>('quantity')} pieces × ${money(row.read<int>('unit_price_paisa'))}\nRecorded cost: ${money(row.read<int>('cost_paisa'))}\nFreight: ${money(row.read<int>('allocated_freight_paisa'))}',
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
