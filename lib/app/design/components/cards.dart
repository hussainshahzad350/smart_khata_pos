import 'package:flutter/material.dart';
import '../tokens.dart';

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
