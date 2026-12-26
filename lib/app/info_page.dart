import 'package:flutter/material.dart';

import 'design.dart';

class InfoPage extends StatelessWidget {
  const InfoPage({super.key, required this.title, required this.rows});
  final String title;
  final Map<String, String> rows;

  @override
  Widget build(BuildContext context) => KhataScaffold(
    title: title,
    body: ListView(
      padding: const EdgeInsetsDirectional.all(AppTokens.gap),
      children: [
        SurfaceCard(
          child: Column(
            children: [
              for (final e in rows.entries)
                ListTile(title: Text(e.key), subtitle: Text(e.value)),
            ],
          ),
        ),
      ],
    ),
  );
}
