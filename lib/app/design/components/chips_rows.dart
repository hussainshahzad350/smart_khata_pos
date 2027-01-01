import 'package:flutter/material.dart';

import '../tokens.dart';
import 'cards.dart';
import 'money.dart';

enum StatusTone { neutral, positive, caution, error }

class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.icon = Icons.info_outline,
    this.tone = StatusTone.neutral,
  });
  final String label;
  final IconData icon;
  final StatusTone tone;
  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final color = switch (tone) {
      StatusTone.neutral => p.grey,
      StatusTone.positive => p.green,
      StatusTone.caution => p.amber,
      StatusTone.error => p.error,
    };
    final background = switch (tone) {
      StatusTone.neutral => p.avatar,
      StatusTone.positive => p.greenTint,
      StatusTone.caution => p.amberTint,
      StatusTone.error => p.errorTint,
    };
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: AppTokens.innerGap,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(fontSize: AppTokens.caption, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class EntryTile extends StatelessWidget {
  const EntryTile({
    super.key,
    required this.title,
    required this.amount,
    required this.onTap,
    this.subtitle,
    this.icon = Icons.receipt_long_outlined,
    this.cancelled = false,
    this.amountCaption,
    this.grouped = false,
  });
  final String title;
  final String? subtitle, amountCaption;
  final int amount;
  final IconData icon;
  final bool cancelled;
  final bool grouped;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final tile = InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsetsDirectional.symmetric(
          horizontal: AppTokens.gap,
          vertical: grouped ? 12 : AppTokens.gap,
        ),
        child: LayoutBuilder(
          builder: (context, b) {
            final identity = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon),
                const SizedBox(width: AppTokens.innerGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontWeight: AppTokens.weightMedium,
                          decoration: cancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          subtitle!,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (cancelled) ...[
                        const SizedBox(height: AppTokens.innerGap),
                        const StatusChip(
                          label: 'Cancelled',
                          icon: Icons.undo_rounded,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
            final amountWidget = Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (amount == 0 && !cancelled)
                  Text(
                    amountCaption ?? 'No payment',
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else
                  AmountText(
                    amount,
                    signed: true,
                    decoration: cancelled ? TextDecoration.lineThrough : null,
                    textAlign: TextAlign.end,
                    color: cancelled
                        ? context.khata.grey
                        : amount > 0
                        ? context.khata.green
                        : context.khata.ink,
                  ),
                if (amountCaption != null && (amount != 0 || cancelled))
                  Text(
                    amountCaption!,
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            );
            return MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
                    b.maxWidth < 280
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      identity,
                      const SizedBox(height: AppTokens.innerGap),
                      amountWidget,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: identity),
                      const SizedBox(width: AppTokens.innerGap),
                      Expanded(flex: 2, child: amountWidget),
                    ],
                  );
          },
        ),
      ),
    );
    return grouped ? tile : SectionCard(padding: EdgeInsets.zero, child: tile);
  }
}

class ActionRow extends StatelessWidget {
  const ActionRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(
      title,
      style: const TextStyle(fontWeight: AppTokens.weightMedium),
    ),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: Icon(
      Directionality.of(context) == TextDirection.rtl
          ? Icons.chevron_left
          : Icons.chevron_right,
    ),
    onTap: onTap,
  );
}

/// Subtle directional fade on the trailing edge of horizontal chip strips.
class HorizontalEdgeFade extends StatelessWidget {
  const HorizontalEdgeFade({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: isRtl ? Alignment.centerRight : Alignment.centerLeft,
        end: isRtl ? Alignment.centerLeft : Alignment.centerRight,
        colors: const [Colors.white, Colors.white, Colors.transparent],
        stops: const [0.0, 0.90, 1.0],
      ).createShader(bounds),
      child: child,
    );
  }
}

class KhataOption<T> {
  const KhataOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.searchText,
  });
  final T value;
  final String label;
  final String? subtitle;
  final String? searchText;
}

/// Displays a rounded bottom-sheet picker matching the Select account style.
Future<T?> showKhataOptionPicker<T>({
  required BuildContext context,
  required String title,
  required List<KhataOption<T>> options,
  T? selectedValue,
  bool searchable = false,
  String searchHint = 'Search',
  String emptyText = 'No matches found.',
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: context.khata.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
  ),
  builder: (ctx) => _KhataOptionPickerSheet<T>(
    title: title,
    options: options,
    selectedValue: selectedValue,
    searchable: searchable,
    searchHint: searchHint,
    emptyText: emptyText,
  ),
);

class _KhataOptionPickerSheet<T> extends StatefulWidget {
  const _KhataOptionPickerSheet({
    required this.title,
    required this.options,
    required this.selectedValue,
    required this.searchable,
    required this.searchHint,
    required this.emptyText,
  });
  final String title;
  final List<KhataOption<T>> options;
  final T? selectedValue;
  final bool searchable;
  final String searchHint;
  final String emptyText;

  @override
  State<_KhataOptionPickerSheet<T>> createState() =>
      _KhataOptionPickerSheetState<T>();
}

class _KhataOptionPickerSheetState<T>
    extends State<_KhataOptionPickerSheet<T>> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final query = _search.text.trim().toLowerCase();
    final filtered = widget.options.where((o) {
      if (query.isEmpty) return true;
      final hay = '${o.label} ${o.subtitle ?? ''} ${o.searchText ?? ''}'
          .toLowerCase();
      return hay.contains(query);
    }).toList();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.72;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight + bottomInset),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          AppTokens.gap,
          AppTokens.innerGap,
          AppTokens.gap,
          bottomInset + AppTokens.gap,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: p.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: AppTokens.compactGap),
            Text(
              widget.title,
              style: VisualTokens.sectionTitle.copyWith(color: p.ink),
            ),
            if (widget.searchable) ...[
              const SizedBox(height: AppTokens.innerGap),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: widget.searchHint,
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: AppTokens.innerGap),
            if (filtered.isEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  vertical: AppTokens.sectionGap,
                ),
                child: Text(
                  widget.emptyText,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.grey),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: p.divider),
                  itemBuilder: (context, index) {
                    final option = filtered[index];
                    final selected = option.value == widget.selectedValue;
                    return ListTile(
                      minVerticalPadding: 12,
                      contentPadding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 4,
                      ),
                      title: Text(
                        option.label,
                        style: TextStyle(
                          fontWeight: selected
                              ? AppTokens.weightMedium
                              : AppTokens.weightRegular,
                          color: p.ink,
                        ),
                      ),
                      subtitle: option.subtitle == null
                          ? null
                          : Text(
                              option.subtitle!,
                              style: TextStyle(color: p.grey),
                            ),
                      trailing: selected
                          ? Icon(Icons.check, color: p.violet)
                          : null,
                      onTap: () => Navigator.pop(context, option.value),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Outlined form field that triggers a rounded bottom-sheet picker.
class KhataPickerField extends StatelessWidget {
  const KhataPickerField({
    super.key,
    required this.label,
    required this.valueText,
    required this.onTap,
    this.hintText,
    this.enabled = true,
  });
  final String label;
  final String? valueText;
  final String? hintText;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.khata;
    final hasValue = valueText != null && valueText!.isNotEmpty;
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      child: InputDecorator(
        isEmpty: !hasValue,
        decoration: InputDecoration(
          labelText: label,
          hintText: hintText,
          enabled: enabled,
          suffixIcon: Icon(
            Icons.keyboard_arrow_down,
            color: enabled ? p.grey : p.border,
          ),
        ),
        child: hasValue
            ? Text(
                valueText!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppTokens.body,
                  color: enabled ? p.ink : p.grey,
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

