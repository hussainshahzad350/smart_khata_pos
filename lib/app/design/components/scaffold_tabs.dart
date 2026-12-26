import 'package:flutter/material.dart';
import '../tokens.dart';
import 'bars_banners.dart';

/// Plain 56 dp chrome at normal text size; grows only when a title needs reflow.
class KhataScaffold extends StatelessWidget {
  const KhataScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.tab = false,
    this.navigation,
    this.actions,
    this.headerTabs,
    this.footer,
    this.fab,
    this.titleWidget,
    this.compactBack = false,
    this.footerPadding = const EdgeInsets.all(AppTokens.gap),
  });
  final String title;
  final String? subtitle;
  final Widget body;
  final Widget? titleWidget;
  final bool compactBack;
  final EdgeInsetsGeometry footerPadding;
  final bool tab;
  final Widget? navigation, headerTabs, footer, fab;
  final List<Widget>? actions;
  @override
  Widget build(BuildContext context) {
    final width =
        MediaQuery.sizeOf(context).width -
        (tab ? 32 : 88) -
        (actions?.length ?? 0) * AppTokens.touch;
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style:
            Theme.of(context).appBarTheme.titleTextStyle ??
            const TextStyle(fontSize: AppTokens.title),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 3,
    )..layout(maxWidth: width.clamp(80.0, double.infinity));
    final toolbarHeight = (painter.height + AppTokens.gap).clamp(
      AppTokens.appBar,
      double.infinity,
    );
    painter.dispose();
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        key: const ValueKey('khata-appbar'),
        title: titleWidget ?? Text(title, maxLines: 3),
        toolbarHeight: titleWidget == null ? toolbarHeight : AppTokens.appBar,
        titleSpacing: compactBack && Navigator.canPop(context)
            ? AppTokens.innerGap
            : AppTokens.gap,
        automaticallyImplyLeading: !tab,
        leadingWidth: compactBack ? AppTokens.touch : null,
        leading: compactBack && Navigator.canPop(context)
            ? const Align(
                child: SizedBox.square(
                  dimension: AppTokens.touch,
                  child: BackButton(
                    style: ButtonStyle(
                      padding: WidgetStatePropertyAll(
                        EdgeInsetsDirectional.only(start: AppTokens.innerGap),
                      ),
                    ),
                  ),
                ),
              )
            : null,
        actions: actions,
        shape: Border(bottom: BorderSide(color: context.khata.divider)),
      ),
      bottomNavigationBar:
          navigation ??
          (footer is StickySummaryBar
              ? footer
              : footer == null
              ? null
              : SafeArea(
                  top: false,
                  child: Container(
                    color: context.khata.surface,
                    padding: footerPadding,
                    child: footer,
                  ),
                )),
      floatingActionButton: fab,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (subtitle != null && subtitle!.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                AppTokens.gap,
                AppTokens.innerGap,
                AppTokens.gap,
                AppTokens.innerGap,
              ),
              child: Text(
                subtitle!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (headerTabs != null)
            Padding(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: AppTokens.gap,
              ),
              child: headerTabs!,
            ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class KhataHeaderTabs extends StatelessWidget {
  const KhataHeaderTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final buttons = [
      for (var i = 0; i < labels.length; i++)
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: selected == i
                ? context.khata.violet
                : context.khata.grey,
            backgroundColor: selected == i
                ? context.khata.info
                : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.radius),
            ),
          ),
          onPressed: () => onChanged(i),
          child: Text(labels[i], textAlign: TextAlign.center, softWrap: false),
        ),
    ];
    if (MediaQuery.textScalerOf(context).scale(1) > 1.3 && labels.length > 2) {
      return Wrap(spacing: 8, runSpacing: 4, children: buttons);
    }
    return Row(
      children: [for (final button in buttons) Expanded(child: button)],
    );
  }
}
