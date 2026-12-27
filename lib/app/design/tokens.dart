import 'package:flutter/material.dart';

abstract final class VisualTokens {
  static const splashWordmark = TextStyle(
    fontSize: 34,
    fontWeight: AppTokens.weightBold,
    letterSpacing: -0.3,
    color: onHero,
  );
  static const splashTagline = TextStyle(
    fontSize: 16,
    height: 1.4,
    color: Color(0xe0ffffff),
  );
  static const receiptShadow = 0.1;
  static const receiptExportBackground = Color(0xfff4f6fa);
  static const receiptNameFlex = 3;
  static const receiptBusiness = TextStyle(
    fontSize: 22,
    fontWeight: AppTokens.weightBold,
  );
  static const receiptTotal = TextStyle(
    fontSize: 24,
    fontWeight: AppTokens.weightBold,
  );
  static const receiptDash = 4.0, receiptDashGap = 3.0, receiptRule = 1.5;
  static const searchLeading = 46.0;
  static const stepperValueWidth = 28.0;
  static const priceDigits = 5.0;
  static const pricePrefixSize = 10.0;
  static const disabledControl = Color(0xffb6bbcb);
  static const tradeTitle = TextStyle(
    fontSize: 20,
    fontWeight: AppTokens.weightBold,
  );
  static const homeActivityCount = 6;
  static const actionText = TextStyle(
    fontFamily: AppTokens.fontFamily,
    fontSize: 16,
    fontWeight: AppTokens.weightMedium,
  );
  static const sectionTitle = TextStyle(
    fontSize: 16,
    fontWeight: AppTokens.weightBold,
  );
  static const receiptBandInset = 6.0;
  static const splashFill = Color(0xff1b365d);
  static const onHero = Colors.white;
  static const onHeroMuted = Color(0xccffffff);
  static const onHeroStatLabel = Color(0xf2ffffff);
  static const heroPanel = Color(0x24ffffff);
  static const lightBand = Color(0xfff8f9fc);
  static const bandBlend = 0.18;
  static const activityHeight = 56.0, bandHeight = 28.0, activityAvatar = 36.0;
  static const hairline = 1.0, currencyGap = 3.0, currencyFraction = 0.5;
  static const micro = TextStyle(
    fontSize: 11,
    fontWeight: AppTokens.weightMedium,
    letterSpacing: 0.8,
  );
  static const title15 = TextStyle(
    fontSize: 15,
    fontWeight: AppTokens.weightMedium,
    fontFamily: AppTokens.fontFamily,
  );
  static const statColumns = 3, statGap = 12.0, eyeLeading = 36.0;
  static const profitEyeReserve = 22.0, eyeIconSize = 14.0, eyeGap = 4.0;
  static const compactBackShift = -8.0;
  static const brandArtboard = 128.0;
  static const brandStrokeStart = Offset(39, 34),
      brandStrokeEnd = Offset(39, 94);
  static const brandJoint = Offset(43, 66),
      brandUpper = Offset(88, 29),
      brandLower = Offset(89, 99);
  static const splashTileRadiusFraction = 0.25;
  static const wordmark = TextStyle(
    fontSize: 18,
    fontWeight: AppTokens.weightBold,
    letterSpacing: -0.2,
  );
  static const _figures = [FontFeature.tabularFigures()];
  static const numHero = TextStyle(
    fontSize: 34,
    fontWeight: AppTokens.weightBold,
    height: 1.15,
    fontFeatures: _figures,
  );
  static const numLarge = TextStyle(
    fontSize: 26,
    fontWeight: AppTokens.weightBold,
    fontFeatures: _figures,
  );
  static const numRow = TextStyle(
    fontSize: 15,
    fontWeight: AppTokens.weightMedium,
    fontFeatures: _figures,
  );
  static const numStat = TextStyle(
    fontSize: 15,
    fontWeight: AppTokens.weightMedium,
    fontFeatures: _figures,
  );
}

/// Phase A: one source for the revised visual language.
abstract final class AppTokens {
  static const weightRegular = FontWeight.w400;
  static const weightMedium = FontWeight.w500;
  static const weightBold = FontWeight.w700;
  static const productPriceWidth = 120.0, activityAmountWidth = 112.0;
  static const compactLineWidth = 296.0, lineAmountWidth = 56.0;
  static const fieldInset = 4.0, productNameLines = 2;
  static const compactGap = 12.0, rowHeight = 60.0, iconCircle = 40.0;
  static const primaryHeight = 56.0, receiptWidth = 360.0, receiptRatio = 3.0;
  static const largeTextThreshold = 1.3, sheetFraction = .85;
  static const compactFieldWidth = 80.0;
  static const fontFamily = 'Roboto';
  static const primary = Color(0xff1b365d), primaryDeep = Color(0xff152b4c);
  static const ink = Color(0xff121a28), muted = Color(0xff5b657a);
  static const canvas = Color(0xfff4f6fa), surface = Colors.white;
  static const border = Color(0xffe1e6ef), positive = Color(0xff1f7a4d);
  static const caution = Color(0xffb45309), danger = Color(0xffbb263d);
  static const accentTint = Color(0xffe6ecf5), positiveTint = Color(0xffe6f3ec);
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
  static const gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppTokens.primary, Color(0xff24477a)],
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
  Color get primaryButton => dark ? const Color(0xff2e5b9a) : AppTokens.primary;
  LinearGradient get heroGradient => dark
      ? const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff1d3b66), AppTokens.primaryDeep],
        )
      : KhataTokens.gradient;
  Color get heroFill =>
      dark ? const Color(0xff1d3b66) : VisualTokens.splashFill;
  Color get bandFill => dark
      ? Color.lerp(surface, divider, VisualTokens.bandBlend)!
      : VisualTokens.lightBand;
  Color get canvas => dark ? const Color(0xff0d131d) : AppTokens.canvas;
  Color get surface => dark ? const Color(0xff151e2d) : AppTokens.surface;
  Color get ink => dark ? const Color(0xfff1f5fa) : AppTokens.ink;
  Color get grey => dark ? const Color(0xff95a3ba) : AppTokens.muted;
  Color get violet => dark ? const Color(0xff8bb6f0) : AppTokens.primary;
  Color get brandText => violet;
  Color get divider => dark ? const Color(0xff253248) : AppTokens.border;
  Color get field => divider;
  Color get border => divider;
  Color get avatar => dark ? const Color(0xff1e2a3d) : AppTokens.canvas;
  Color get info => dark ? const Color(0xff1e304b) : AppTokens.accentTint;
  Color get green => dark ? const Color(0xff83daad) : AppTokens.positive;
  Color get greenTint =>
      dark ? const Color(0xff193f2e) : AppTokens.positiveTint;
  Color get amber => dark ? const Color(0xffffce80) : AppTokens.caution;
  Color get amberTint => dark ? const Color(0xff43331e) : AppTokens.cautionTint;
  Color get error => dark ? const Color(0xffffa0b0) : AppTokens.danger;
  Color get errorTint => dark ? const Color(0xff492332) : AppTokens.dangerTint;
  Color get disabledControl =>
      dark ? const Color(0xff535b73) : VisualTokens.disabledControl;
  LinearGradient get gradient => heroGradient;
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
