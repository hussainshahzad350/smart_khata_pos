import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('application source uses supported Roboto weights', () {
    final unsupported = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => file.readAsStringSync().contains('FontWeight.w600'))
        .map((file) => file.path)
        .toList();
    expect(unsupported, isEmpty);
  });
}
