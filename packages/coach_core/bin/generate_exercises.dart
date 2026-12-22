/// Writes lib/src/exercise_names.dart from the app's exercise catalogue. Run it after every change there:
///   cd packages/coach_core && dart run bin/generate_exercises.dart
/// It reads the catalogue as text, because the app's own model needs Flutter.
library;

import 'dart:io';

import 'package:coach_core/src/catalogue_source.dart';

void main(List<String> args) {
  final root = args.isEmpty ? '../..' : args.first;
  final source = File('$root/$cataloguePath').readAsStringSync();
  final target = File('$root/packages/coach_core/lib/src/exercise_names.dart');
  target.writeAsStringSync(exerciseTableSource(source));
  stdout.writeln('${readCatalogue(source).length} exercises -> ${target.path}');
}
