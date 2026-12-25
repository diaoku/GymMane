import 'package:coach_core/golden.dart';
import 'package:test/test.dart';

void main() {
  test('the same input gives the same result here as in every other place', () => expect(runGolden(), goldenHashes));
}
