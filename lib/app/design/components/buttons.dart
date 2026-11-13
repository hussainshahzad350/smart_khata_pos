import 'package:flutter/material.dart';
import '../tokens.dart';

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
