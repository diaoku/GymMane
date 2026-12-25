import 'package:coach_core/golden.dart';
import 'package:test/test.dart';

void main() => test('the shared rules give the same result on the server as in the app', () => expect(runGolden(), goldenHashes));
