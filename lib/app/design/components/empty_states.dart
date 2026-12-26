import 'package:flutter/material.dart';
import '../tokens.dart';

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
    padding: const EdgeInsetsDirectional.symmetric(
      vertical: 32,
      horizontal: 16,
    ),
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
