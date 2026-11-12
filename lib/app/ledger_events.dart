import 'package:flutter/foundation.dart';

/// UI invalidation only; the database remains the source of financial truth.
final ledgerRevision = ValueNotifier<int>(0);
void notifyLedgerChanged() => ledgerRevision.value++;
