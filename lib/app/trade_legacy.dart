import 'package:drift/drift.dart' show QueryRow;
import 'package:flutter/material.dart';
import '../core/display_dates.dart';
import '../core/finance.dart';
import '../l10n/redesign_strings.dart';
import 'design.dart';
import 'redesign_models.dart' show recordLabel;
import 'redesign_widgets.dart' show LoadingSkeleton;

String _signedPieces(int delta) {
  final sign = delta > 0
      ? '+'
      : delta < 0
      ? '-'
      : '';
  return '$sign${R.pieces(delta.abs())}';
}

/// Read-only line costs or product movements from the committed ledger.
class LedgerDetailPage extends StatefulWidget {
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
  State<LedgerDetailPage> createState() => _LedgerDetailPageState();
}

class _LedgerDetailPageState extends State<LedgerDetailPage> {
  late Future<List<QueryRow>> _future = widget.load();

  void _retry() {
    setState(() {
      _future = widget.load();
    });
  }

  @override
  Widget build(BuildContext context) => KhataScaffold(
    title: widget.title,
    body: FutureBuilder<List<QueryRow>>(
      future: _future,
      builder: (c, s) {
        if (s.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsetsDirectional.all(AppTokens.gap),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(R.recordsError, textAlign: TextAlign.center),
                  TextButton(onPressed: _retry, child: const Text(R.retry)),
                ],
              ),
            ),
          );
        }
        if (!s.hasData) return const LoadingSkeleton();
        final rows = s.data!;
        if (rows.isEmpty) {
          return ListView(
            padding: const EdgeInsetsDirectional.all(AppTokens.gap),
            children: const [Text('No stock movements yet.')],
          );
        }
        return ListView.separated(
          padding: const EdgeInsetsDirectional.all(AppTokens.gap),
          itemCount: rows.length,
          separatorBuilder: (_, _) =>
              const SizedBox(height: AppTokens.compactGap),
          itemBuilder: (_, index) {
            final row = rows[index];
            return SurfaceCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                title: Text(
                  widget.product
                      ? '${recordLabel(row.read<String>('type'), existingStock: true)} · ${readableDate(row.read<String>('local_day'))}'
                      : row.read<String>('name'),
                ),
                subtitle: Text(
                  widget.product
                      ? '${_signedPieces(row.read<int>('quantity_delta'))} · ${money(row.read<int>('value_delta_paisa'))} cost change'
                      : '${R.pieces(row.read<int>('quantity'))} × ${money(row.read<int>('unit_price_paisa'))}\nRecorded cost: ${money(row.read<int>('cost_paisa'))}\nFreight: ${money(row.read<int>('allocated_freight_paisa'))}',
                ),
              ),
            );
          },
        );
      },
    ),
  );
}
