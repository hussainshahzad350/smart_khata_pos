import '../core/display_dates.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/finance.dart';
import 'ledger_events.dart';
export 'glossary.dart';

/// Phase A: one source for the revised visual language.
abstract final class AppTokens {
  static const productPriceWidth = 120.0, activityAmountWidth = 112.0;
  static const compactLineWidth = 296.0, lineAmountWidth = 56.0;
  static const fieldInset = 4.0, productNameLines = 2;
  static const compactGap = 12.0, rowHeight = 60.0, iconCircle = 40.0;
  static const primaryHeight = 56.0, receiptWidth = 360.0, receiptRatio = 3.0;
  static const largeTextThreshold = 1.3, sheetFraction = .85;
  static const compactFieldWidth = 80.0;
  static const fontFamily = 'Roboto';
  static const primary = Color(0xff5a4bda), primaryDeep = Color(0xff3f34a8);
  static const ink = Color(0xff1f2a44), muted = Color(0xff5f6b85);
  static const canvas = Color(0xfff5f6fa), surface = Colors.white;
  static const border = Color(0xffdde1ec), positive = Color(0xff1f7a4d);
  static const caution = Color(0xffb45309), danger = Color(0xffbb263d);
  static const accentTint = Color(0xffeeebff), positiveTint = Color(0xffe6f3ec);
  static const cautionTint = Color(0xfffff2e5), dangerTint = Color(0xfffde8eb);
  static const gap = 16.0, sectionGap = 24.0, innerGap = 8.0;
  static const radius = 12.0, appBar = 56.0, input = 52.0, touch = 48.0;
  static const title = 20.0, body = 14.0, caption = 12.0;
  static const heroAmount = 28.0, listAmount = 16.0, navigation = 64.0;
  static const logo = 56.0, splashLogo = 72.0, welcomeTitle = 28.0;
  static const splashTitle = 24.0, contentWidth = 480.0;
}

/// Compatibility names for existing pages while phases B/C migrate their layouts.
@immutable
class KhataTokens extends ThemeExtension<KhataTokens> {
  const KhataTokens();
  static const violet = AppTokens.primary,
      violetPressed = AppTokens.primaryDeep;
  static const canvas = AppTokens.canvas,
      surface = AppTokens.surface,
      ink = AppTokens.ink;
  static const grey = AppTokens.muted,
      divider = AppTokens.border,
      field = AppTokens.border;
  static const avatar = AppTokens.canvas,
      info = AppTokens.accentTint,
      border = AppTokens.border;
  static const green = AppTokens.positive, greenTint = AppTokens.positiveTint;
  static const amber = AppTokens.caution, amberTint = AppTokens.cautionTint;
  static const error = AppTokens.danger, errorTint = AppTokens.dangerTint;
  static const gap = AppTokens.gap,
      small = AppTokens.innerGap,
      radius = AppTokens.radius;
  static const fieldRadius = AppTokens.radius, touch = AppTokens.touch;
  // Kept for source compatibility; no page or action paints a gradient in Phase A.
  static const gradient = LinearGradient(
    colors: [AppTokens.primaryDeep, AppTokens.primaryDeep],
  );
  @override
  KhataTokens copyWith() => this;
  @override
  KhataTokens lerp(covariant KhataTokens? other, double t) => this;
}

@immutable
class KhataPalette extends ThemeExtension<KhataPalette> {
  const KhataPalette({required this.dark});
  final bool dark;
  Color get canvas => dark ? const Color(0xff141722) : AppTokens.canvas;
  Color get surface => dark ? const Color(0xff202535) : AppTokens.surface;
  Color get ink => dark ? const Color(0xffedf0fa) : AppTokens.ink;
  Color get grey => dark ? const Color(0xffb8c1d5) : AppTokens.muted;
  Color get violet => dark ? const Color(0xffbdb2ff) : AppTokens.primary;
  Color get divider => dark ? const Color(0xff41495e) : AppTokens.border;
  Color get field => divider;
  Color get border => divider;
  Color get avatar => dark ? const Color(0xff2c3245) : AppTokens.canvas;
  Color get info => dark ? const Color(0xff302a4c) : AppTokens.accentTint;
  Color get green => dark ? const Color(0xff83daad) : AppTokens.positive;
  Color get greenTint =>
      dark ? const Color(0xff193f2e) : AppTokens.positiveTint;
  Color get amber => dark ? const Color(0xffffce80) : AppTokens.caution;
  Color get amberTint => dark ? const Color(0xff43331e) : AppTokens.cautionTint;
  Color get error => dark ? const Color(0xffffa0b0) : AppTokens.danger;
  Color get errorTint => dark ? const Color(0xff492332) : AppTokens.dangerTint;
  LinearGradient get gradient => KhataTokens.gradient;
  @override
  KhataPalette copyWith({bool? dark}) => KhataPalette(dark: dark ?? this.dark);
  @override
  KhataPalette lerp(covariant KhataPalette? other, double t) =>
      t < .5 ? this : other ?? this;
}

extension KhataAppearance on BuildContext {
  KhataPalette get khata =>
      Theme.of(this).extension<KhataPalette>() ??
      KhataPalette(dark: Theme.of(this).brightness == Brightness.dark);
}

ThemeData khataLightTheme() => khataTheme(Brightness.light);
ThemeData khataDarkTheme() => khataTheme(Brightness.dark);
ThemeData khataTheme(Brightness brightness) {
  final p = KhataPalette(dark: brightness == Brightness.dark);
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(AppTokens.radius),
  );
  final overlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: p.dark ? Brightness.light : Brightness.dark,
    systemNavigationBarColor: p.surface,
    systemNavigationBarIconBrightness: p.dark
        ? Brightness.light
        : Brightness.dark,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: AppTokens.primary,
          brightness: brightness,
        ).copyWith(
          primary: p.violet,
          onPrimary: p.dark ? AppTokens.primaryDeep : Colors.white,
          surface: p.surface,
          onSurface: p.ink,
          error: p.error,
          secondary: p.violet,
          outline: p.border,
          surfaceTint: Colors.transparent,
        ),
    extensions: [p],
    scaffoldBackgroundColor: p.canvas,
    fontFamily: AppTokens.fontFamily,
    textTheme: TextTheme(
      headlineLarge: TextStyle(
        fontSize: AppTokens.heroAmount,
        fontWeight: FontWeight.w600,
      ),
      headlineMedium: TextStyle(
        fontSize: AppTokens.heroAmount,
        fontWeight: FontWeight.w600,
      ),
      headlineSmall: TextStyle(
        fontSize: AppTokens.title,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: TextStyle(
        fontSize: AppTokens.title,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: TextStyle(
        fontSize: AppTokens.listAmount,
        fontWeight: FontWeight.w600,
      ),
      titleSmall: TextStyle(
        fontSize: AppTokens.body,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: TextStyle(fontSize: AppTokens.body, height: 1.45),
      bodyMedium: TextStyle(fontSize: AppTokens.body, height: 1.45),
      bodySmall: TextStyle(
        fontSize: AppTokens.caption,
        height: 1.4,
        color: p.grey,
      ),
    ).apply(bodyColor: p.ink, displayColor: p.ink),
    iconTheme: IconThemeData(color: p.violet, size: 24),
    appBarTheme: AppBarTheme(
      backgroundColor: p.surface,
      foregroundColor: p.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: AppTokens.appBar,
      titleTextStyle: TextStyle(
        color: p.ink,
        fontFamily: AppTokens.fontFamily,
        fontSize: AppTokens.title,
        fontWeight: FontWeight.w600,
      ),
      systemOverlayStyle: overlay,
    ),
    dividerTheme: DividerThemeData(
      color: p.divider,
      thickness: 1,
      space: AppTokens.sectionGap,
      indent: 0,
      endIndent: 0,
    ),
    dividerColor: p.divider,
    cardTheme: CardThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: shape.copyWith(side: BorderSide(color: p.border)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.dark ? p.canvas : p.canvas,
      isDense: true,
      floatingLabelBehavior: FloatingLabelBehavior.auto,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppTokens.gap,
        vertical: AppTokens.gap,
      ),
      constraints: const BoxConstraints(minHeight: AppTokens.input),
      labelStyle: TextStyle(color: p.grey, fontSize: AppTokens.body),
      hintStyle: TextStyle(color: p.grey, fontSize: AppTokens.body),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        borderSide: BorderSide(color: p.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        borderSide: BorderSide(color: p.violet, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(AppTokens.touch, AppTokens.touch),
        backgroundColor: AppTokens.primary,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gap,
          vertical: 14,
        ),
        textStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontSize: AppTokens.body,
          fontWeight: FontWeight.w600,
        ),
        elevation: 0,
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(AppTokens.touch, AppTokens.touch),
        foregroundColor: p.violet,
        side: BorderSide(color: p.violet),
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.gap,
          vertical: 14,
        ),
        shape: shape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(AppTokens.touch, AppTokens.touch),
        textStyle: const TextStyle(
          fontFamily: AppTokens.fontFamily,
          fontSize: AppTokens.body,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      minVerticalPadding: AppTokens.innerGap,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppTokens.gap),
      iconColor: p.violet,
      textColor: p.ink,
      subtitleTextStyle: TextStyle(
        fontFamily: AppTokens.fontFamily,
        color: p.grey,
        fontSize: AppTokens.caption,
        height: 1.4,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: shape,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.radius),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: shape,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.info,
      height: AppTokens.navigation,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: AppTokens.caption,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w400,
          color: s.contains(WidgetState.selected) ? p.violet : p.grey,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 24,
          color: s.contains(WidgetState.selected) ? p.violet : p.grey,
        ),
      ),
    ),
  );
}

/// A quiet, bordered section. Sections are separated with space, not shadows.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppTokens.gap),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.khata.surface,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      border: Border.all(color: context.khata.border),
    ),
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(AppTokens.radius),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class SurfaceCard extends SectionCard {
  const SurfaceCard({
    super.key,
    required super.child,
    super.padding,
    this.history = false,
  });
  final bool history;
}

class FormList extends StatelessWidget {
  const FormList({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.all(AppTokens.gap),
  });
  final List<Widget> children;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) =>
      ListView(padding: padding, children: children);
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.style,
  }) : icon = null;
  const PrimaryButton.icon({
    super.key,
    required this.onPressed,
    required Widget this.icon,
    required Widget label,
    this.style,
  }) : child = label;
  const PrimaryButton.tonal({
    super.key,
    required this.onPressed,
    required this.child,
    this.style,
  }) : icon = null;
  final VoidCallback? onPressed;
  final Widget child;
  final Widget? icon;
  final ButtonStyle? style;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: style,
    child: icon == null
        ? child
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon!,
              const SizedBox(width: AppTokens.innerGap),
              Flexible(child: child),
            ],
          ),
  );
}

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
  });
  final String title;
  final String? subtitle;
  final Widget body;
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
        title: Text(title, maxLines: 3),
        toolbarHeight: toolbarHeight,
        titleSpacing: AppTokens.gap,
        automaticallyImplyLeading: !tab,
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
                    padding: const EdgeInsets.all(AppTokens.gap),
                    child: footer,
                  ),
                )),
      floatingActionButton: fab,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (subtitle != null && subtitle!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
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
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.gap),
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

/// Integer-paisa formatting that stays on one line and scales down to fit.
class AmountText extends StatelessWidget {
  const AmountText(
    this.amount, {
    super.key,
    this.size = AppTokens.listAmount,
    this.color,
    this.signed = false,
    this.textAlign = TextAlign.end,
    this.currency = 'PKR',
    this.decoration,
  });
  final int amount;
  final double size;
  final Color? color;
  final bool signed;
  final TextAlign textAlign;
  final String currency;
  final TextDecoration? decoration;
  @override
  Widget build(BuildContext context) {
    final sign = amount < 0
        ? '\u2212'
        : signed && amount > 0
        ? '+'
        : '';
    final number = money(amount).replaceFirst('PKR ', '').replaceFirst('-', '');
    final displaySize = size > AppTokens.heroAmount
        ? AppTokens.heroAmount
        : size;
    final style = TextStyle(
      decoration: decoration,
      fontSize: displaySize,
      fontWeight: FontWeight.w600,
      color: color ?? context.khata.ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: textAlign == TextAlign.center
          ? Alignment.center
          : textAlign == TextAlign.start || textAlign == TextAlign.left
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: sign),
            TextSpan(
              text: '$currency ',
              style: const TextStyle(fontSize: AppTokens.caption),
            ),
            TextSpan(text: number),
          ],
        ),
        style: style,
        textAlign: textAlign,
        softWrap: false,
        maxLines: 1,
        semanticsLabel:
            '${amount < 0
                ? 'minus '
                : signed && amount > 0
                ? 'plus '
                : ''}$currency $number',
      ),
    );
  }
}

/// Display-only quantity and unit price; the currency and price stay together.
class UnitPriceText extends StatelessWidget {
  const UnitPriceText({super.key, required this.quantity, required this.price});
  final int quantity, price;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text('$quantity × ', style: Theme.of(context).textTheme.bodySmall),
      Flexible(
        child: AmountText(
          price,
          size: AppTokens.caption,
          textAlign: TextAlign.start,
        ),
      ),
    ],
  );
}

/// Summary values retain integer paisa until their display widget formats them.
class _SummaryValue extends StatelessWidget {
  const _SummaryValue(
    this.value, {
    this.size = AppTokens.body,
    this.textAlign = TextAlign.start,
  });
  final Object value;
  final double size;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) => value is int
      ? AmountText(value as int, size: size, textAlign: textAlign)
      : Text(
          value.toString(),
          textAlign: textAlign,
          style: TextStyle(
            fontSize: size,
            fontWeight: size == 20 ? FontWeight.w700 : FontWeight.w600,
          ),
        );
}

/// A label and amount, aligned to the right edge and stacked for enlarged text.
class MoneyRow extends StatelessWidget {
  const MoneyRow({
    super.key,
    required this.label,
    required this.amount,
    this.size = AppTokens.listAmount,
    this.signed = false,
    this.color,
  });
  final String label;
  final int amount;
  final double size;
  final bool signed;
  final Color? color;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final value = AmountText(
        amount,
        size: size,
        signed: signed,
        color: color,
        textAlign: TextAlign.end,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child:
            MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
                bounds.maxWidth < 280
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [Text(label), value],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: Text(label)),
                  const SizedBox(width: AppTokens.innerGap),
                  Expanded(flex: 2, child: value),
                ],
              ),
      );
    },
  );
}

/// Receipt amounts share the app's PKR currency and typography.
class MoneyText extends AmountText {
  const MoneyText(
    super.amount, {
    super.key,
    super.size = AppTokens.heroAmount,
    super.color,
    super.signed,
  }) : super(currency: 'PKR');
}

enum StatusTone { neutral, positive, caution }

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
    };
    final background = switch (tone) {
      StatusTone.neutral => p.avatar,
      StatusTone.positive => p.greenTint,
      StatusTone.caution => p.amberTint,
    };
    return Container(
      padding: const EdgeInsets.symmetric(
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
        padding: EdgeInsets.symmetric(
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
                          fontWeight: FontWeight.w600,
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

/// Cash movement and its active date range, independent of the current balance.
class HistoryCashSummary extends StatelessWidget {
  const HistoryCashSummary({super.key, required this.amount, this.range});
  final int amount;
  final DateTimeRange? range;

  @override
  Widget build(BuildContext context) {
    final dates = range;
    final period = dates == null
        ? 'All dates'
        : dates.start == dates.end
        ? readableDate(dates.start.toIso8601String())
        : '${readableDate(dates.start.toIso8601String())} – ${readableDate(dates.end.toIso8601String())}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Cash change · $period',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        AmountText(amount, signed: true),
        const SizedBox(height: 4),
        Text(
          'For the selected dates and filters. Includes opening cash when shown.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// The shared review footer, ready for the Phase B purchase/sale screen migration.
class StickySummaryBar extends StatelessWidget {
  const StickySummaryBar({
    super.key,
    required this.total,
    required this.onReview,
    this.label = 'Total',
    this.reviewLabel = 'Review',
    this.helper,
  });
  final int total;
  final VoidCallback? onReview;
  final String label, reviewLabel;
  final String? helper;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.khata.surface,
      border: Border(top: BorderSide(color: context.khata.border)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.gap),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, b) {
                final summary = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.bodySmall),
                    AmountText(total, size: AppTokens.heroAmount),
                  ],
                );
                final button = PrimaryButton(
                  onPressed: onReview,
                  child: Text(reviewLabel),
                );
                return MediaQuery.textScalerOf(context).scale(1) > 1.3
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          summary,
                          const SizedBox(height: AppTokens.innerGap),
                          button,
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: summary),
                          const SizedBox(width: AppTokens.gap),
                          button,
                        ],
                      );
              },
            ),
            if (helper != null) ...[
              const SizedBox(height: AppTokens.innerGap),
              Text(helper!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      ),
    ),
  );
}

class InfoBanner extends StatelessWidget {
  const InfoBanner(
    this.message, {
    super.key,
    this.warning = false,
    this.error = false,
    this.content,
  });
  final String message;
  final Widget? content;
  final bool warning, error;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: error
          ? context.khata.errorTint
          : warning
          ? context.khata.amberTint
          : context.khata.info,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          error || warning ? Icons.warning_amber_rounded : Icons.info_outline,
          color: error
              ? context.khata.error
              : warning
              ? context.khata.amber
              : context.khata.violet,
        ),
        const SizedBox(width: 12),
        Expanded(child: content ?? Text(message)),
      ],
    ),
  );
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
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}

class EmptyMessage extends StatelessWidget {
  const EmptyMessage({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.search,
    this.action,
  });
  final String title, message;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
    child: Column(
      children: [
        CircleAvatar(
          radius: 55,
          backgroundColor: context.khata.info,
          child: CircleAvatar(
            radius: 38,
            backgroundColor: context.khata.surface,
            child: Icon(icon, size: 40),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.khata.grey),
        ),
        ?action,
      ],
    ),
  );
}

/// Responsive metric grid, reflowing at narrow widths or large text.
class MetricGrid extends StatelessWidget {
  const MetricGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, b) {
      final columns =
          b.maxWidth < 280 || MediaQuery.textScalerOf(c).scale(1) > 1.3 ? 1 : 2;
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final child in children)
            SizedBox(
              width: columns == 1 ? b.maxWidth : (b.maxWidth - 16) / 2,
              child: child,
            ),
        ],
      );
    },
  );
}

/// A common receipt, atomic confirmation and completed-save route.
class ReviewPage extends StatefulWidget {
  const ReviewPage({
    super.key,
    required this.title,
    required this.amountLabel,
    required this.amount,
    required this.rows,
    required this.before,
    required this.after,
    required this.onConfirm,
    this.note,
    this.noteContent,
    this.confirmLabel = 'Confirm',
    this.destructive = false,
  });
  final String title, amountLabel, confirmLabel;
  final int amount, before, after;
  final Map<String, Object> rows;
  final String? note;
  final Widget? noteContent;
  final bool destructive;
  final Future<SavedReceipt> Function() onConfirm;
  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  bool saving = false;
  String? error;
  Future<void> confirm() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final saved = await widget.onConfirm();
      notifyLedgerChanged();
      if (mounted) {
        Navigator.pushReplacement<void, void>(
          context,
          MaterialPageRoute(builder: (_) => SavedPage(receipt: saved)),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error =
              'Not saved. ${e.toString().replaceFirst('Bad state: ', '')} Your details are still here.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: KhataScaffold(
      title: widget.title,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (error != null) ...[
            InfoBanner(error!, error: true),
            const SizedBox(height: 12),
          ],
          SizedBox(
            width: double.infinity,
            child: PrimaryButton(
              style: widget.destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: KhataTokens.error,
                      foregroundColor: Colors.white,
                    )
                  : null,
              onPressed: saving ? null : confirm,
              child: Text(saving ? 'Saving…' : widget.confirmLabel),
            ),
          ),
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Back to edit'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            child: Column(
              children: [
                Text(
                  widget.amountLabel,
                  style: TextStyle(color: context.khata.grey),
                ),
                const SizedBox(height: 12),
                MoneyText(widget.amount, size: 36),
                const Divider(height: 32),
                for (final row in widget.rows.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: LayoutBuilder(
                      builder: (c, b) =>
                          b.maxWidth < 300 ||
                              MediaQuery.textScalerOf(c).scale(1) > 1.3
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  row.key,
                                  style: TextStyle(color: context.khata.grey),
                                ),
                                _SummaryValue(row.value),
                              ],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    row.key,
                                    style: TextStyle(color: context.khata.grey),
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: _SummaryValue(
                                    row.value,
                                    textAlign: TextAlign.end,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.khata.info,
              borderRadius: BorderRadius.circular(14),
            ),
            child: MetricGrid(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Cash before'),
                    MoneyText(widget.before, size: 20),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Cash after'),
                    MoneyText(
                      widget.after,
                      size: 20,
                      color: context.khata.violet,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (widget.note != null || widget.noteContent != null) ...[
            const SizedBox(height: 16),
            InfoBanner(widget.note ?? '', content: widget.noteContent),
          ],
          if (error != null) ...[
            const SizedBox(height: 16),
            InfoBanner(error!, error: true),
          ],
        ],
      ),
    ),
  );
}

class SavedReceipt {
  const SavedReceipt(
    this.title,
    this.summary,
    this.rows, {
    this.secondaryLabel,
    this.secondary,
  });
  final String title, summary;
  final Map<String, Object> rows;
  final String? secondaryLabel;
  final WidgetBuilder? secondary;
}

class SavedPage extends StatelessWidget {
  const SavedPage({super.key, required this.receipt});
  final SavedReceipt receipt;
  void home(BuildContext c) => Navigator.popUntil(c, (route) => route.isFirst);
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) home(context);
    },
    child: KhataScaffold(
      title: receipt.title,
      subtitle: receipt.summary,
      tab: true,
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            child: PrimaryButton(
              onPressed: () => home(context),
              child: const Text('Back to Home'),
            ),
          ),
          if (receipt.secondary != null)
            OutlinedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: receipt.secondary!),
              ),
              child: Text(receipt.secondaryLabel ?? 'View in History'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: CircleAvatar(
                    radius: 36,
                    backgroundColor: context.khata.greenTint,
                    child: Icon(
                      Icons.check_rounded,
                      color: context.khata.green,
                      size: 44,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                for (final e in receipt.rows.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          e.key,
                          style: TextStyle(color: context.khata.grey),
                        ),
                        const SizedBox(height: 4),
                        _SummaryValue(e.value, size: 20),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
