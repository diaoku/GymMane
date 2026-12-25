import 'canonical.dart';
import 'exercise_table.dart';
import 'words.dart';

enum InjuryLevel {
  mild('کم'),
  medium('متوسط'),
  strong('زیاد');

  const InjuryLevel(this.fa);

  final String fa;

  static InjuryLevel? of(Object? name) => values.asNameMap()[name];
}

/// Names of the load groups for people.
const loadNames = {
  'squat': 'اسکات و خم‌شدن زانو زیر بار',
  'deepknee': 'خم‌شدن عمیق زانو',
  'lunge': 'لانج و استپ',
  'legpress': 'پرس پا و هاک',
  'kneeext': 'جلو پا',
  'kneeflex': 'پشت پا',
  'hinge': 'ددلیفت و خم‌شدن از لگن',
  'bentrow': 'زیربغل خم',
  'axial': 'بار روی ستون فقرات',
  'spineflex': 'کرانچ و خم‌کردن کمر',
  'antiext': 'پلانک و ثبات شکم',
  'twist': 'چرخش و خم‌شدن به پهلو',
  'spineext': 'فیله‌ی کمر',
  'press': 'پرس سینه و شنا',
  'dip': 'دیپ',
  'fly': 'فلای و پول‌اور',
  'overhead': 'حرکت‌های بالای سر',
  'pullup': 'بارفیکس و آویزان‌شدن',
  'pulldown': 'لت از بالا',
  'row': 'قایقی',
  'raise': 'نشر جانب و جلو',
  'rear': 'سرشانه‌ی پشت',
  'curl': 'جلو بازو',
  'triceps': 'پشت بازو',
  'wristcurl': 'مچ',
  'grip': 'گرفتن محکم وزنه',
  'wristload': 'وزن بدن روی کف دست',
  'impact': 'پرش، دویدن و ورزش‌های ضربه‌ای',
  'calf': 'ساق',
  'adduct': 'داخل ران',
  'abduct': 'بیرون ران',
  'thrust': 'پل و هیپ‌تراست',
  'climb': 'پله و سربالایی',
  'rowerg': 'دستگاه پارویی',
  'bike': 'دوچرخه',
  'walk': 'پیاده‌روی',
  'throw': 'پرتاب، ضربه با دست و شنا در آب',
  'neck': 'شراگ و فشار روی گردن',
};

/// One body area: what each level blocks on top of the level before, what can be done instead, and when to see a
/// doctor. This is general training knowledge and not a diagnosis.
class InjuryArea {
  const InjuryArea(this.id, this.fa,
      {required this.mild, required this.medium, required this.strong, this.muscles = const {}, required this.instead, required this.signs});

  final String id;
  final String fa;
  final Set<String> mild;
  final Set<String> medium;
  final Set<String> strong;

  /// At the strong level every move for these muscles is blocked too, stretches included.
  final Set<String> muscles;

  /// Exercises to offer, best first. Those a level blocks are left out.
  final List<String> instead;
  final List<String> signs;

  Set<String> blockedLoads(InjuryLevel level) => {
        ...mild,
        if (level != InjuryLevel.mild) ...medium,
        if (level == InjuryLevel.strong) ...strong,
      };
}

/// Signs that belong to a doctor, whatever the area.
const generalSigns = [
  'فشار یا درد داخل قفسه‌ی سینه',
  'تنگی نفس در حال استراحت',
  'غش یا سرگیجه‌ی شدید',
  'بی‌حسی یا گزگز دست یا پا',
  'کم‌شدن ناگهانی قدرت',
  'ورم یا تغییر شکل بعد از ضربه',
  'تب همراه با تمرین',
];

const injuryAreas = {
  'neck': InjuryArea('neck', 'گردن',
      mild: {'neck'},
      medium: {'overhead', 'axial', 'impact'},
      strong: {'pullup', 'pulldown', 'bentrow', 'hinge', 'raise', 'throw', 'twist'},
      muscles: {'trapezius'},
      instead: ['7zdxRTl', 'leg-extension', 'C5jncD2', 'WbNq5Xu', '7I6LNUG', 'hip-thrust', 'cycling'],
      signs: ['دردی که از گردن به دست تیر می‌کشد', 'سردرد شدید و ناگهانی']),
  'shoulder': InjuryArea('shoulder', 'شانه',
      mild: {'overhead', 'dip'},
      medium: {'press', 'fly', 'raise', 'pullup', 'throw'},
      strong: {'pulldown', 'row', 'bentrow', 'rear', 'triceps', 'curl', 'axial', 'hinge', 'wristload', 'rowerg', 'grip'},
      muscles: {'shoulders'},
      instead: ['fUBheHs', 'face-pull', 'band-pull-apart', '7zdxRTl', 'leg-extension', 'C5jncD2', 'hip-thrust', 'cycling'],
      signs: ['شانه‌ای که از جا در رفته یا شکلش عوض شده', 'ناتوانی در بالا بردن دست بعد از ضربه']),
  'elbow': InjuryArea('elbow', 'آرنج',
      mild: {'triceps', 'dip', 'wristcurl'},
      medium: {'curl', 'pullup', 'press', 'overhead', 'throw'},
      strong: {'row', 'bentrow', 'pulldown', 'grip', 'wristload', 'hinge', 'rowerg'},
      muscles: {'biceps', 'triceps', 'forearm'},
      instead: ['7zdxRTl', 'leg-extension', 'C5jncD2', 'hip-thrust', 'machine-lateral-raise', 'pec-deck', 'plank-hold', 'cycling'],
      signs: ['ناتوانی در صاف یا خم کردن آرنج بعد از ضربه']),
  'wrist': InjuryArea('wrist', 'مچ دست',
      mild: {'wristload', 'wristcurl'},
      medium: {'grip', 'dip', 'throw'},
      strong: {'curl', 'press', 'overhead', 'row', 'bentrow', 'pulldown', 'pullup', 'hinge', 'triceps', 'raise', 'fly', 'rowerg'},
      muscles: {'forearm'},
      instead: ['7zdxRTl', 'leg-extension', 'C5jncD2', 'hip-thrust', 'WbNq5Xu', 'machine-lateral-raise', 'TFqbd8t', 'cycling'],
      signs: ['ورم و درد مچ بعد از زمین‌خوردن']),
  'upper_back': InjuryArea('upper_back', 'بالای کمر',
      mild: {'bentrow', 'neck'},
      medium: {'row', 'pullup', 'axial', 'overhead', 'rowerg', 'hinge'},
      strong: {'pulldown', 'rear', 'dip', 'twist', 'throw', 'impact'},
      muscles: {'back', 'trapezius'},
      instead: ['7zdxRTl', 'leg-extension', 'C5jncD2', 'hip-thrust', 'WbNq5Xu', 'dead-bug', 'cycling'],
      signs: ['دردی که با نفس‌کشیدن بدتر می‌شود']),
  'lower_back': InjuryArea('lower_back', 'پایین کمر',
      mild: {'hinge', 'bentrow', 'spineflex', 'twist', 'spineext'},
      medium: {'axial', 'impact', 'rowerg', 'squat', 'deepknee', 'throw'},
      strong: {'lunge', 'legpress', 'overhead', 'climb', 'row', 'pullup'},
      muscles: {'lowerback'},
      instead: ['7zdxRTl', '7I6LNUG', 'WbNq5Xu', 'leg-extension', 'C5jncD2', 'bird-dog', 'dead-bug', 'glute-bridge', 'walking'],
      signs: ['بی‌اختیاری ادرار یا مدفوع', 'بی‌حسی بین پاها', 'دردی که تا زیر زانو تیر می‌کشد']),
  'hip': InjuryArea('hip', 'لگن',
      mild: {'impact', 'deepknee', 'adduct'},
      medium: {'squat', 'lunge', 'hinge', 'abduct', 'climb'},
      strong: {'legpress', 'thrust', 'spineflex', 'walk', 'bike', 'rowerg', 'axial'},
      muscles: {'glutes'},
      instead: ['clamshell', 'glute-bridge', 'leg-extension', 'C5jncD2', 'WbNq5Xu', '7I6LNUG', 'RVwzP10', 'plank-hold'],
      signs: ['ناتوانی در ایستادن روی پا بعد از زمین‌خوردن']),
  'knee': InjuryArea('knee', 'زانو',
      mild: {'impact', 'deepknee', 'kneeext'},
      medium: {'squat', 'lunge', 'legpress', 'climb'},
      strong: {'kneeflex', 'hinge', 'calf', 'adduct', 'bike', 'walk', 'rowerg'},
      muscles: {'quads'},
      instead: ['hip-thrust', 'glute-bridge', 'C5jncD2', 'wQ2c4XD', 'clamshell', 'side-lying-leg-raise', 'plank-hold', 'dead-bug'],
      signs: ['قفل‌شدن یا خالی‌کردن زانو', 'ناتوانی در وزن انداختن روی پا']),
  'ankle': InjuryArea('ankle', 'مچ پا',
      mild: {'impact', 'calf'},
      medium: {'squat', 'lunge', 'deepknee', 'climb'},
      strong: {'hinge', 'legpress', 'axial', 'walk', 'bike', 'rowerg'},
      muscles: {'calves'},
      instead: ['leg-extension', 'C5jncD2', 'hip-thrust', 'SpYC0Kp', 'fUBheHs', 'plank-hold'],
      signs: ['ناتوانی در چهار قدم راه‌رفتن بعد از پیچ‌خوردن', 'ورم، گرمی و درد یک ساق']),
  'chest': InjuryArea('chest', 'عضله‌ی سینه',
      mild: {'fly', 'dip'},
      medium: {'press', 'throw'},
      strong: {'overhead', 'pullup', 'pulldown', 'raise', 'wristload'},
      muscles: {'chest'},
      instead: ['fUBheHs', '7zdxRTl', 'leg-extension', 'C5jncD2', 'hip-thrust', 'dead-bug', 'cycling'],
      signs: ['کبودی بزرگ یا گودی ناگهانی در سینه یا زیربغل']),
  'hamstring': InjuryArea('hamstring', 'پشت ران',
      mild: {'impact', 'kneeflex'},
      medium: {'hinge', 'lunge', 'deepknee'},
      strong: {'squat', 'legpress', 'thrust', 'climb', 'rowerg', 'bike'},
      muscles: {'hamstrings'},
      instead: ['leg-extension', 'clamshell', 'SpYC0Kp', 'fUBheHs', 'RVwzP10', 'plank-hold', 'dead-bug'],
      signs: ['صدای پارگی یا کبودی بزرگ پشت ران']),
  'groin': InjuryArea('groin', 'کشاله‌ی ران',
      mild: {'adduct', 'impact', 'deepknee'},
      medium: {'lunge', 'squat'},
      strong: {'hinge', 'legpress', 'climb', 'abduct', 'bike', 'rowerg', 'spineflex'},
      instead: ['leg-extension', 'C5jncD2', 'hip-thrust', 'SpYC0Kp', 'fUBheHs', 'plank-hold'],
      signs: ['برآمدگی در کشاله‌ی ران']),
  // No table fits: only the moves the person picks are blocked.
  'other': InjuryArea('other', 'جای دیگر', mild: {}, medium: {}, strong: {}, instead: [], signs: []),
};

/// Areas of the check-in, where shoulder and knee carry their side.
(String area, String side) areaOfPain(String key) => switch (key) {
      final k when k.endsWith('_l') => (k.substring(0, k.length - 2), 'left'),
      final k when k.endsWith('_r') => (k.substring(0, k.length - 2), 'right'),
      _ => (injuryAreas.containsKey(key) ? key : 'other', ''),
    };

/// A stored injury: `{id, area, side, since, level, note, block, closed, changedAt}`. Open until the person closes
/// it. The side does not change what is blocked.
class Injury {
  const Injury({
    required this.id,
    required this.area,
    this.side = '',
    required this.since,
    required this.level,
    this.note = '',
    this.block = const {},
    this.closed = '',
    this.changedAt = '',
  });

  final String id;
  final String area;
  final String side;
  final String since;
  final InjuryLevel level;
  final String note;

  /// Exercises the person added.
  final Set<String> block;
  final String closed;
  final String changedAt;

  bool get open => closed.isEmpty;

  Map<String, Object?> toJson() => {
        'id': id,
        'area': area,
        if (side.isNotEmpty) 'side': side,
        'since': since,
        'level': level.name,
        if (note.isNotEmpty) 'note': note,
        if (block.isNotEmpty) 'block': block.toList()..sort(),
        if (closed.isNotEmpty) 'closed': closed,
        if (changedAt.isNotEmpty) 'changedAt': changedAt,
      };

  /// An unknown area or level is kept and treated carefully, never dropped.
  static Injury? fromJson(Object? j) {
    if (j is! Map || '${j['id'] ?? ''}'.isEmpty) return null;
    String text(String k) => j[k] is String ? j[k] as String : '';
    return Injury(
      id: '${j['id']}',
      area: text('area'),
      side: text('side'),
      since: text('since'),
      level: InjuryLevel.of(j['level']) ?? InjuryLevel.strong,
      note: text('note'),
      block: {for (final x in j['block'] is List ? j['block'] as List : const []) if (x is String) x},
      closed: text('closed'),
      changedAt: text('changedAt'),
    );
  }
}

List<Injury> openInjuries(Object? raw) =>
    [for (final x in raw is List ? raw : const []) ?Injury.fromJson(x)].where((i) => i.open).toList();

/// Whether an open injury rules out this move.
bool isBlocked(ExerciseRow e, Iterable<Injury> injuries) => blockingInjury(e, injuries) != null;

Injury? blockingInjury(ExerciseRow e, Iterable<Injury> injuries) {
  for (final i in injuries) {
    if (!i.open) continue;
    if (i.block.contains(e.id)) return i;
    final area = injuryAreas[i.area];
    if (area == null) continue;
    if (area.blockedLoads(i.level).any(e.loads.contains)) return i;
    if (i.level == InjuryLevel.strong && area.muscles.contains(e.muscle)) return i;
  }
  return null;
}

/// Up to [count] allowed moves instead of [e]: for the same muscle first, then what the area offers. Empty when
/// nothing fits, and then the move is left out.
List<ExerciseRow> replacementsFor(ExerciseRow e, Iterable<Injury> injuries,
    {bool Function(ExerciseRow)? available, int count = 3, Set<String> skip = const {}}) {
  final list = injuries.toList();
  bool ok(ExerciseRow r) =>
      r.id != e.id && !skip.contains(r.id) && !r.stretch && !isBlocked(r, list) && (available == null || available(r));
  final offered = [
    for (final i in list)
      if (i.open) ...?injuryAreas[i.area]?.instead,
  ];
  int rank(ExerciseRow r) => (offered.contains(r.id) ? 0 : 2) + (r.equipment == e.equipment ? 0 : 1);
  final same = [for (final r in exerciseTable.values) if (r.muscle == e.muscle && r.mode == e.mode && ok(r)) r];
  final order = {for (final (n, r) in same.indexed) r.id: n};
  same.sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : order[a.id]! - order[b.id]!);
  final out = <String, ExerciseRow>{for (final r in same.take(count)) r.id: r};
  for (final id in offered) {
    if (out.length >= count) break;
    final r = exerciseTable[id];
    if (r != null && ok(r)) out[id] = r;
  }
  return out.values.toList();
}

/// The content of the printed page of one injury, from the same table the app blocks by.
({List<({String load, String fa, List<ExerciseRow> moves})> blocked, List<ExerciseRow> own, List<ExerciseRow> instead, List<String> signs})
    injurySheet(Injury i) {
  final area = injuryAreas[i.area] ?? injuryAreas['other']!;
  final loads = area.blockedLoads(i.level);
  final all = exerciseTable.values;
  final byLoad = [
    for (final load in loadNames.keys)
      if (loads.contains(load))
        (load: load, fa: loadNames[load]!, moves: [for (final e in all) if (e.loads.contains(load)) e]),
  ];
  final listed = {for (final g in byLoad) for (final e in g.moves) e.id};
  return (
    blocked: byLoad,
    own: [
      for (final e in all)
        if (!listed.contains(e.id) && isBlocked(e, [i])) e,
    ],
    instead: [for (final id in area.instead) ?exerciseTable[id]].where((e) => !isBlocked(e, [i])).toList(),
    signs: [...area.signs, ...generalSigns],
  );
}

/// Changes with any row of the table or any load of an exercise. A professional's mark is stored with this value
/// and no longer holds when it differs.
final String injuryTableVersion = contentHash({
  'areas': [
    for (final a in injuryAreas.values)
      [a.id, a.fa, for (final s in [a.mild, a.medium, a.strong, a.muscles]) s.toList()..sort(), a.instead, a.signs],
  ],
  'general': generalSigns,
  'loads': {for (final e in exerciseTable.values) e.id: [e.muscle, ...e.loads.toList()..sort()]},
});

/// Whether a mark `{by, at, version}` of a professional still belongs to this table.
bool injuryTableChecked(Object? mark) =>
    mark is Map && mark['version'] == injuryTableVersion && '${mark['by'] ?? ''}'.trim().isNotEmpty;

enum WarningSign {
  none,

  /// Could be harmless; one question decides.
  ask,

  /// The doctor's text, without any AI.
  clear,
}

const _noWords = {
  'ندارم', 'نداره', 'ندارد', 'نداری', 'نداشتم', 'نداشت', 'نیست', 'نیستم', 'نبود', 'نشدم', 'نشد', 'نشده', 'نکردم', 'نکرده', //
  'نکرد', 'نمی', 'نمیکنه', 'نمیکند', 'نمیشه', 'no', 'not', 'never',
};

/// Words that may stand between a sign and its "no".
const _fillers = {'اصلا', 'هم', 'که', 'دیگه', 'دیگر', 'هیچ', 'هیچی', 'واقعا', 'خدا', 'رو', 'شکر'};

/// Whether [pattern] stands in [words] without a "no" that belongs to it, which is only the very next word.
bool _tells(List<String> words, RegExp pattern) {
  final text = words.join(' ');
  for (final m in pattern.allMatches(text)) {
    final next = text.substring(m.end).trim().split(' ').where((w) => !_fillers.contains(w)).firstOrNull;
    final before = text.substring(0, m.start).trim().split(' ').last;
    if (!_noWords.contains(next) && !const {'no', 'not', 'without', 'بدون'}.contains(before)) return true;
  }
  return false;
}

const _hit = 'ضربه|افتادم|افتاده|زمین خورد|خوردم زمین|پیچ خورد';
const _swelling = 'ورم|باد کرد|کج شد';

/// Signs that stand within one clause.
final _clearSigns = [
  for (final p in const [
    r'(فشار|سنگینی|سوزش|درد)( \S+){0,3} (داخل|توی|تو) (قفسه|سینه)',
    r'(فشار|سنگینی|سوزش)( \S+){0,2} قفسه',
    r'قفسه( \S+){0,3} (فشار|سنگین)',
    r'تنگی نفس|نفس تنگی|نفسم (بالا|در) نمی|نفسم نمی ?(اد|یاد)',
    r'نمی ?(تونم|توانم|تونستم|توانستم)( \S+)? نفس',
    r'(^| )(غش|از حال رفت\S*|بی ?هوش)(?= |$)',
    r'سرگیجه( \S+){0,2} (شدید|بد)|شدید( \S+)? سرگیجه',
    // «بی حس و حال» only means tired.
    r'(^| )بی ?حس(ی|ه|م|ن)?(?= |$)(?! و ?حال)|گز ?گز|مور ?مور',
    r'(دست|پا|بازو|زانو|شانه|شونه)\S*( \S+){0,2} (قدرت|زور|جون)( \S+){0,2} (ندار|رفت)',
    r'از جا در رفت|بی ?اختیاری',
    r'chest pressure|chest( \S+)? tight|tight(ness)? (in )?(my |the )?chest|(can t|cannot|couldn t) breathe|faint|passed out|numb|tingling|short(ness)? of breath|(severe|very) dizz',
  ])
    RegExp(p),
];

/// Signs made of two things that may be told in two sentences.
final _pairs = [
  (RegExp(_hit), RegExp(_swelling)),
  (RegExp(r'(^| )تب( |$)'), RegExp('تمرین|ورزش|باشگاه')),
];

final _askSigns = [
  for (final p in const [
    r'(درد|فشار)( \S+){0,2} (قفسه|سینه|سینم)\S*',
    r'(قفسه|سینه|سینم)\S*( \S+){0,3} (درد|فشار|می ?سوز|تیر)',
    // Not «پرس سینه سنگین».
    r'(سینم|سینه ا?م) سنگین',
    r'قلبم( \S+){0,2} (درد|تیر|فشار|می ?سوز)|درد( \S+)? قلبم?( |$)',
    r'chest( \S+){0,2} (pain|hurt)|pain( \S+){0,3} chest',
  ])
    RegExp(p),
];

/// Looks for signs that belong to a doctor in what a person wrote. "درد سینه" may be a sore muscle, so it is asked
/// first. Rather one question too many than one sign missed.
WarningSign warningSignIn(String message) {
  final all = wordsOf(message);
  final clauses = [for (final c in clausesOf(message)) wordsOf(c)];
  bool tells(RegExp p) => clauses.any((c) => _tells(c, p));
  if (_clearSigns.any(tells) || _pairs.any((p) => tells(p.$1) && tells(p.$2)) || _tells(all, _clearSigns.first)) {
    return WarningSign.clear;
  }
  return _askSigns.any(tells) ? WarningSign.ask : WarningSign.none;
}
