/// Prints the present fingerprints for lib/golden.dart.
library;

import 'dart:io';

import 'package:coach_core/golden.dart';

void main() {
  runGolden().forEach((k, v) => stdout.writeln("  '$k': '$v',"));
}
