import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'design.dart';

/// The same Ledger K is used by Flutter, native splash and adaptive launcher.
class LedgerMark extends StatelessWidget {
  const LedgerMark({
    super.key,
    this.size = AppTokens.logo,
    this.inverse = false,
  });
  final double size;
  final bool inverse;
  @override
  Widget build(BuildContext context) => Image.asset(
    inverse
        ? 'assets/branding/splash-mark.png'
        : 'assets/branding/ledger-mark.png',
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}

/// Solid splash, never held on screen by a timer.
class BrandLoadingPage extends StatelessWidget {
  const BrandLoadingPage({super.key});
  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      statusBarColor: AppTokens.primaryDeep,
      systemNavigationBarColor: AppTokens.primaryDeep,
    ),
    child: Scaffold(
      backgroundColor: AppTokens.primaryDeep,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.gap),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LedgerMark(size: AppTokens.splashLogo, inverse: true),
                    const SizedBox(height: AppTokens.gap),
                    Text(
                      AppStrings.appName,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge!.copyWith(
                        color: VisualTokens.onHero,
                        fontSize: AppTokens.splashTitle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            PositionedDirectional(
              bottom: AppTokens.sectionGap,
              start: AppTokens.gap,
              end: AppTokens.gap,
              child: Text(
                'Offline. Private. Yours.',
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall!.copyWith(color: VisualTokens.onHero),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// First launch only. A shop name here is a draft, never an opening posting.
class WelcomePage extends StatefulWidget {
  const WelcomePage({
    super.key,
    required this.onSetup,
    required this.onRestore,
    this.initialName = '',
    this.onNameChanged,
  });
  final VoidCallback onSetup, onRestore;
  final String initialName;
  final ValueChanged<String>? onNameChanged;
  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  late final name = TextEditingController(text: widget.initialName);
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, bounds) => SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: AppTokens.contentWidth,
                minHeight: bounds.maxHeight,
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  AppTokens.gap,
                  AppTokens.sectionGap,
                  AppTokens.gap,
                  AppTokens.gap,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: LedgerMark(),
                        ),
                        const SizedBox(height: AppTokens.sectionGap),
                        Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: 'Stock, sales and cash.\n'),
                              TextSpan(
                                text: 'Always clear.',
                                style: TextStyle(color: context.khata.violet),
                              ),
                            ],
                          ),
                          style: Theme.of(context).textTheme.headlineLarge!
                              .copyWith(
                                fontSize: AppTokens.welcomeTitle,
                                fontWeight: AppTokens.weightBold,
                              ),
                        ),
                        const SizedBox(height: AppTokens.gap),
                        Text(
                          'Record purchases and sales, and always know your stock and cash.',
                          style: Theme.of(context).textTheme.bodyMedium!
                              .copyWith(color: context.khata.grey),
                        ),
                        const SizedBox(height: AppTokens.sectionGap),
                        TextField(
                          controller: name,
                          onChanged: widget.onNameChanged,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.organizationName],
                          decoration: const InputDecoration(
                            labelText: 'Shop name (optional)',
                            hintText: 'You can enter this during setup',
                          ),
                        ),
                        const SizedBox(height: AppTokens.sectionGap),
                        const _Feature('Know what is in stock'),
                        const SizedBox(height: AppTokens.innerGap),
                        const _Feature('See your cash at a glance'),
                        const SizedBox(height: AppTokens.sectionGap),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PrimaryButton(
                          onPressed: widget.onSetup,
                          child: const Text(AppStrings.setup),
                        ),
                        const SizedBox(height: AppTokens.innerGap),
                        OutlinedButton(
                          onPressed: widget.onRestore,
                          child: const Text(AppStrings.restore),
                        ),
                        const SizedBox(height: AppTokens.gap),
                        Text(
                          AppStrings.reassurance,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Feature extends StatelessWidget {
  const _Feature(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        Icons.check_circle_outline,
        color: context.khata.violet,
        size: AppTokens.title,
      ),
      const SizedBox(width: AppTokens.innerGap),
      Expanded(child: Text(label)),
    ],
  );
}
