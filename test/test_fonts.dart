import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads Flutter's bundled Roboto (and optionally MaterialIcons) fonts using
/// exact TitleCase filenames so tests work on both Windows and Linux.
Future<void> loadTestFonts({bool includeIcons = true}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final config =
      jsonDecode(await File('.dart_tool/package_config.json').readAsString())
          as Map<String, dynamic>;
  final root = Uri.parse('${config['flutterRoot']}/');

  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(
      File.fromUri(
        root.resolve('bin/cache/artifacts/material_fonts/Roboto-$weight.ttf'),
      ).readAsBytes().then(ByteData.sublistView),
    );
  }
  await roboto.load();

  if (includeIcons) {
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File.fromUri(
          root.resolve(
            'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
          ),
        ).readAsBytes().then(ByteData.sublistView),
      );
    await icons.load();
  }
}
