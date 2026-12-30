import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../core/contact_and_whatsapp.dart';
import '../core/finance.dart';
import '../data/shop_database.dart';
import 'design.dart';
import 'ledger_events.dart';

/// Opens the modal sheet to create or edit a unified customer/supplier account.
///
/// Returns the created/edited account ID, or `null` if cancelled.
Future<String?> showAddEditAccountSheet(
  BuildContext context, {
  required ShopDatabase db,
  AccountSummary? existing,
  ContactPickerService contactPicker = const ContactPickerService(),
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: context.khata.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
  ),
  builder: (_) => _AddEditAccountSheet(
    db: db,
    existing: existing,
    contactPicker: contactPicker,
  ),
);

class _AddEditAccountSheet extends StatefulWidget {
  const _AddEditAccountSheet({
    required this.db,
    required this.contactPicker,
    this.existing,
  });

  final ShopDatabase db;
  final AccountSummary? existing;
  final ContactPickerService contactPicker;

  @override
  State<_AddEditAccountSheet> createState() => _AddEditAccountSheetState();
}

class _AddEditAccountSheetState extends State<_AddEditAccountSheet> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _noteController = TextEditingController();
  final _openingController = TextEditingController();
  final _operationId = const Uuid().v4();

  /// `true` = "They owe me" (+ receivable), `false` = "I owe them" (- payable).
  bool _theyOweMe = true;
  bool _showOpeningBalance = false;
  bool _saving = false;
  bool _picking = false;
  String? _error;

  bool get _isEditing => widget.existing != null;

  bool get _hasPositiveOpeningBalance {
    final raw = _openingController.text.trim();
    if (raw.isEmpty) return false;
    try {
      return parseMoney(raw) > 0;
    } on FormatException {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _openingController.addListener(() => setState(() {}));
    final existing = widget.existing;
    if (existing != null) {
      _nameController.text = existing.name;
      _phoneController.text = existing.phone ?? '';
      _noteController.text = existing.note ?? '';
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _noteController.dispose();
    _openingController.dispose();
    super.dispose();
  }

  Future<void> _pickFromPhoneBook() async {
    if (_picking || _saving) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picked = await widget.contactPicker.pickContact();
      if (!mounted || picked == null) return;
      if (picked.name.isNotEmpty) _nameController.text = picked.name;
      _phoneController.text = picked.phone;
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = switch (e.code) {
          'MISSING_PHONE' => 'Selected contact has no phone number.',
          'UNAVAILABLE' => 'No contacts app found on this device.',
          'BUSY' => 'Contact picker is already open.',
          _ => 'Could not pick a contact. Enter details manually.',
        };
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _error = 'Contacts picker is unavailable. Enter details manually.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not pick a contact. Enter details manually.';
      });
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter an account name.');
      return;
    }
    var openingPaisa = 0;
    if (!_isEditing) {
      final rawOpening = _openingController.text.trim();
      if (rawOpening.isNotEmpty) {
        try {
          final absOpening = parseMoney(rawOpening);
          openingPaisa = _theyOweMe ? absOpening : -absOpening;
        } on FormatException catch (e) {
          setState(() => _error = e.message);
          return;
        }
      }
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final String id;
      if (_isEditing) {
        id = widget.existing!.id;
        await widget.db.updateAccount(
          id: id,
          name: name,
          phone: _phoneController.text,
          note: _noteController.text,
        );
      } else {
        id = await widget.db.createAccount(
          name: name,
          phone: _phoneController.text,
          note: _noteController.text,
          openingBalancePaisa: openingPaisa,
          operationId: openingPaisa != 0 ? _operationId : null,
        );
      }
      notifyLedgerChanged();
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppTokens.gap,
        AppTokens.gap,
        AppTokens.gap,
        bottomInset + AppTokens.gap,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isEditing ? 'Edit account' : 'Add account',
                    style: VisualTokens.sectionTitle.copyWith(color: p.ink),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  constraints: const BoxConstraints.tightFor(
                    width: AppTokens.touch,
                    height: AppTokens.touch,
                  ),
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.innerGap),
            OutlinedButton.icon(
              onPressed: _saving || _picking ? null : _pickFromPhoneBook,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, AppTokens.touch),
                foregroundColor: p.violet,
                side: BorderSide(color: p.border),
              ),
              icon: const Icon(Icons.contacts_outlined, size: 18),
              label: const Text('Pick from phone book'),
            ),
            const SizedBox(height: AppTokens.compactGap),
            TextField(
              controller: _nameController,
              enabled: !_saving,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Name *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppTokens.compactGap),
            TextField(
              controller: _phoneController,
              enabled: !_saving,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone (optional)',
                hintText: '0300 1234567',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppTokens.compactGap),
            TextField(
              controller: _noteController,
              enabled: !_saving,
              minLines: 1,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Note (optional, private)',
                border: OutlineInputBorder(),
              ),
            ),
            if (!_isEditing) ...[
              const SizedBox(height: AppTokens.innerGap),
              if (!_showOpeningBalance)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _saving
                        ? null
                        : () => setState(() => _showOpeningBalance = true),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, AppTokens.touch),
                      foregroundColor: p.violet,
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add opening balance'),
                  ),
                )
              else ...[
                const SizedBox(height: 4),
                TextField(
                  controller: _openingController,
                  enabled: !_saving,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Opening balance',
                    prefixText: 'PKR ',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_hasPositiveOpeningBalance) ...[
                  const SizedBox(height: AppTokens.innerGap),
                  Wrap(
                    spacing: AppTokens.innerGap,
                    runSpacing: AppTokens.innerGap,
                    children: [
                      ChoiceChip(
                        label: const Text('They owe me'),
                        selected: _theyOweMe,
                        onSelected: _saving
                            ? null
                            : (_) => setState(() => _theyOweMe = true),
                      ),
                      ChoiceChip(
                        label: const Text('I owe them'),
                        selected: !_theyOweMe,
                        onSelected: _saving
                            ? null
                            : (_) => setState(() => _theyOweMe = false),
                      ),
                    ],
                  ),
                ],
              ],
            ],
            if (_error != null) ...[
              const SizedBox(height: AppTokens.compactGap),
              InfoBanner(_error!, error: true),
            ],
            const SizedBox(height: AppTokens.gap),
            SizedBox(
              height: AppTokens.touch,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: p.primaryButton,
                  foregroundColor: VisualTokens.onHero,
                  textStyle: VisualTokens.actionText,
                ),
                child: Text(_isEditing ? 'Save changes' : 'Save account'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
