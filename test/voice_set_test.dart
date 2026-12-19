import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/services/voice_set.dart';

void main() {
  test('Persian words with labels', () {
    final s = parseSpokenSet('صد کیلو هشت تا آرپی‌ای هشت');
    expect(s.weightKg, 100);
    expect(s.reps, 8);
    expect(s.rpe, 8);
  });

  test('compound numbers and halves', () {
    final s = parseSpokenSet('صد و دو و نیم کیلو، دوازده تا');
    expect(s.weightKg, 102.5);
    expect(s.reps, 12);
    expect(s.rpe, isNull);
  });

  test('Persian digits without labels fill weight, reps, rpe', () {
    final s = parseSpokenSet('۸۰ ۱۰ ۷.۵');
    expect(s.weightKg, 80);
    expect(s.reps, 10);
    expect(s.rpe, 7.5);
  });

  test('English', () {
    final s = parseSpokenSet('60 kg 12 reps RPE 9');
    expect(s.weightKg, 60);
    expect(s.reps, 12);
    expect(s.rpe, 9);
  });

  test('colloquial «صد بیست کیلو»', () {
    expect(parseSpokenSet('صد بیست کیلو ده تا').weightKg, 120);
  });
}
