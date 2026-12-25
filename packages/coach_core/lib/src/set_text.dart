import 'numbers.dart';

/// The six kinds of sets, in the order the app stores them.
enum SetType {
  normal(''),
  warmup('w'),
  drop('d'),
  failure('f'),
  restPause('rp'),
  cluster('c');

  const SetType(this.prefix);

  final String prefix;
}

/// One planned or finished set. A missing value is "not said", which is not the same as zero: `10` lets the app
/// choose the weight, `10x0` means without weight.
class SetSpec {
  const SetSpec({
    this.type = SetType.normal,
    this.reps,
    this.repsMax,
    this.rightReps,
    this.weight,
    this.rpe,
    this.sec,
    this.km,
    this.perSide = false,
  });

  final SetType type;

  /// Repetitions, or those of the left side when [rightReps] is given.
  final int? reps;
  final int? repsMax;
  final int? rightReps;

  /// Kilograms.
  final num? weight;
  final num? rpe;
  final int? sec;
  final num? km;

  /// The amount counts for each arm or leg.
  final bool perSide;

  bool get isWarmup => type == SetType.warmup;

  SetSpec withWeight(num? kg, {bool keepRpe = true}) => SetSpec(
      type: type, reps: reps, repsMax: repsMax, rightReps: rightReps, weight: kg, rpe: keepRpe ? rpe : null, sec: sec, km: km, perSide: perSide);

  /// The app's own JSON of a planned set. [rpe] is written as `e`, like in a finished set. Whether a set is per
  /// side belongs to the exercise in the app, not to the set.
  Map<String, Object?> toPlanJson() => {
        'r': ?reps,
        'rm': ?repsMax,
        'w': ?weight,
        if (type != SetType.normal) 'k': type.index,
        'e': ?rpe,
        't': ?sec,
        'km': ?km,
      };

  /// Reads a planned or a finished set of the app. A time set stores its repetitions as 0.
  factory SetSpec.fromJson(Map<Object?, Object?> j, {bool perSide = false}) {
    num? n(String k) => switch (j[k]) { final num v when v.isFinite => v, _ => null };
    final sec = _positive(n('t'))?.toInt(), km = _positive(n('km'));
    final reps = n('r')?.toInt(), left = n('rl')?.toInt(), right = n('rr')?.toInt();
    final sided = left != null && right != null;
    final max = n('rm')?.toInt();
    return SetSpec(
      type: SetType.values[(n('k')?.toInt() ?? 0).clamp(0, SetType.values.length - 1)],
      reps: sided ? left : (reps == 0 && (sec != null || km != null) ? null : reps),
      repsMax: !sided && max != null && reps != null && max > reps ? max : null,
      rightReps: sided ? right : null,
      weight: n('w'),
      rpe: n('e'),
      sec: sec,
      km: km,
      perSide: perSide && !sided,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SetSpec &&
      type == other.type &&
      reps == other.reps &&
      repsMax == other.repsMax &&
      rightReps == other.rightReps &&
      weight == other.weight &&
      rpe == other.rpe &&
      sec == other.sec &&
      km == other.km &&
      perSide == other.perSide;

  @override
  int get hashCode => Object.hash(type, reps, repsMax, rightReps, weight, rpe, sec, km, perSide);

  @override
  String toString() => 'SetSpec(${type.name} $reps-$repsMax/$rightReps x$weight @$rpe ${sec}s ${km}km side:$perSide)';
}

num? _positive(num? v) => v == null || v <= 0 ? null : v;

/// Why a set text cannot be read. [part] is the piece that was not understood.
class SetTextError extends FormatException {
  const SetTextError(super.message, this.part);

  final String part;

  @override
  String toString() => 'SetTextError: $message: "$part"';
}

const maxSets = 30, maxReps = 999, maxWeight = 1000, maxSeconds = 86400, maxKm = 1000;

/// The text is `[kind:]amount[xWeight][@RPE][/side]`, sets separated by `|`:
///
///     w:10x40 | 8-10x80@8 | f:12x20 | 45s | 5km | 12x20/side
///
/// Beyond the protocol, so that everything the app can hold can be written: `10/8` is ten left and eight right,
/// `+` joins amounts (`5km+1800s`), and `*` is a set without an amount.
final _set = RegExp(
    r'^(?:(w|d|f|rp|c):)?(\*|[^x@]+?)(?:x(\d+(?:\.\d+)?)(?:kg)?)?(?:@(\d+(?:\.\d+)?))?(/side)?$');
final _reps = RegExp(r'^(\d{1,3})(?:-(\d{1,3})|/(\d{1,3}))?$');
final _time = RegExp(r'^(\d{1,5})s$');
final _distance = RegExp(r'^(\d+(?:\.\d+)?)km$');

/// Reads a set text. Anything not understood throws [SetTextError]; nothing is guessed.
List<SetSpec> parseSets(String text) {
  final clean = latinDigits(text).toLowerCase().replaceAll('×', 'x');
  if (clean.trim().isEmpty) throw SetTextError('empty', text);
  final parts = clean.split('|');
  if (parts.length > maxSets) throw SetTextError('more than $maxSets sets', text);
  return [for (final p in parts) _parseSet(p)];
}

SetSpec _parseSet(String raw) {
  // Spaces are only allowed around the signs: "1 0x40" is not ten.
  final s = raw.trim().replaceAllMapped(RegExp(r'\s*([:x@+/-])\s*'), (m) => m[1]!);
  final m = _set.firstMatch(s);
  if (m == null) throw SetTextError('unreadable set', raw.trim());
  int? reps, max, right, sec;
  num? km;
  var side = m[5] != null;
  var amount = m[2]!;
  // "/side" may also stand right after the amount: 10/sidex20.
  if (!side && amount.endsWith('/side')) {
    side = true;
    amount = amount.substring(0, amount.length - 5);
  }
  Never bad(String why) => throw SetTextError(why, raw.trim());
  if (amount != '*') {
    for (final a in amount.split('+')) {
      if (_reps.firstMatch(a) case final r?) {
        if (reps != null) bad('two repetition counts');
        reps = int.parse(r[1]!);
        if (r[2] != null) max = int.parse(r[2]!);
        if (r[3] != null) right = int.parse(r[3]!);
      } else if (_time.firstMatch(a) case final t?) {
        if (sec != null) bad('two times');
        sec = int.parse(t[1]!);
      } else if (_distance.firstMatch(a) case final d?) {
        if (km != null) bad('two distances');
        km = num.parse(d[1]!);
      } else {
        bad('unreadable amount');
      }
    }
  }
  if (side && right != null) bad('left and right already given');
  if (side && amount == '*') bad('no amount for each side');
  final spec = SetSpec(
    type: SetType.values.firstWhere((t) => t.prefix == (m[1] ?? '')),
    reps: reps,
    repsMax: max,
    rightReps: right,
    weight: m[3] == null ? null : num.parse(m[3]!),
    rpe: m[4] == null ? null : num.parse(m[4]!),
    sec: sec,
    km: km,
    perSide: side,
  );
  if (_wrong(spec) case final why?) bad(why);
  return spec;
}

String? _wrong(SetSpec s) {
  bool out(num? v, num lo, num hi) => v != null && (!v.isFinite || v < lo || v > hi);
  if (out(s.reps, 0, maxReps) || out(s.rightReps, 0, maxReps)) return 'repetitions out of range';
  if (s.repsMax != null && (s.reps == null || s.repsMax! <= s.reps! || s.repsMax! > maxReps)) return 'bad range';
  if (s.rightReps != null && (s.reps == null || s.repsMax != null || s.perSide)) return 'bad sides';
  if (s.perSide && s.reps == null && s.sec == null && s.km == null) return 'no amount for each side';
  if (out(s.weight, 0, maxWeight)) return 'weight out of range';
  if (out(s.rpe, 1, 10)) return 'RPE out of range';
  if (out(s.sec, 1, maxSeconds)) return 'time out of range';
  if (s.km != null && (out(s.km, 0, maxKm) || s.km == 0)) return 'distance out of range';
  return null;
}

/// Writes sets so that [parseSets] reads the same again. Throws on a set that has no text.
String writeSets(Iterable<SetSpec> sets) {
  final list = sets.toList();
  if (list.isEmpty || list.length > maxSets) throw SetTextError('1 to $maxSets sets', '${list.length}');
  return list.map(_writeSet).join(' | ');
}

String _writeSet(SetSpec s) {
  if (_wrong(s) case final why?) throw SetTextError(why, '$s');
  String plain(num v) {
    final t = numText(v);
    if (t.contains('e')) throw SetTextError('number too small', t);
    return t;
  }

  final amount = [
    if (s.reps != null) '${s.reps}${s.repsMax != null ? '-${s.repsMax}' : s.rightReps != null ? '/${s.rightReps}' : ''}',
    if (s.km != null) '${plain(s.km!)}km',
    if (s.sec != null) '${s.sec}s',
  ];
  return [
    if (s.type.prefix.isNotEmpty) '${s.type.prefix}:',
    amount.isEmpty ? '*' : amount.join('+'),
    if (s.weight != null) 'x${plain(s.weight!)}',
    if (s.rpe != null) '@${plain(s.rpe!)}',
    if (s.perSide) '/side',
  ].join();
}

/// Tempo as four counts, down, pause, up, pause: "3-1-1-0", "31x0". X means as fast as possible.
bool isTempo(String s) => RegExp(r'^(\d{1,2}-){2}(\d{1,2}|[xX])-\d{1,2}$|^\d\d[\dxX]\d$').hasMatch(latinDigits(s));
