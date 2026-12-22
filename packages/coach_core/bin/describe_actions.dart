/// Prints what the model is told about the actions, with a rough count of tokens per topic.
library;

import 'dart:io';

import 'package:coach_core/coach_core.dart';

void main() {
  for (final t in Topic.values) {
    final text = describeActions(t);
    stdout.writeln('## ${t.name}: ${text.length} signs, about ${estimateTokens(text)} tokens\n$text');
  }
}
