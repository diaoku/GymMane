import 'dart:math';

import 'package:coach_core/coach_core.dart' show CoachAction, numText;

import '../ai_access.dart' show CoachError;
import 'coach.dart' show Coach;
import 'memory.dart';
import 'ops.dart';
import 'sharing.dart';

/// The server's part of one checked action: which document it changes, and how.
typedef ServerEdit = ({String doc, void Function(Object doc, Stamp stamp) edit});

CoachError _no(String code, String message, [int status = 400]) => CoachError(code, message, status: status);

CoachError get _notHere => _no('not_here', 'این تغییر روی سرور انجام نمی‌شود.');
CoachError get _missing => _no('no_record', 'این مورد پیدا نشد.', 404);

/// Where the questionnaire keeps an answer that also has its own field.
const _answers = {'days_per_week': 'روز در هفته', 'minutes': 'مدت هر جلسه', 'times': 'زمان تمرین', 'tone': 'سبک مربی', 'disliked': 'غذاهای نامطلوب'};

const weeklyChangeAnswer = 'تغییر وزن هفتگی (کیلو)';

/// [day] is the person's day and [utc] turns a day and time of the app into UTC. [partner] is who `partner` means, looked
/// up before. Throws when the action has no part here, so that nothing is reported as done that was ignored.
ServerEdit serverEdit(CoachAction a, {required String day, required DateTime Function(String day, String time) utc, ({String typed, String? to})? partner}) {
  final f = a.fields;
  Map<String, Object?> map(Object doc) => doc as Map<String, Object?>;

  switch (a.op) {
    case 'log_entry':
      return _log(a, day, utc);

    case 'set_targets' when f['weekly_change'] is num:
      return _profile({weeklyChangeAnswer: numText(f['weekly_change'] as num)});

    case 'set_profile':
      final answers = <String, String>{
        for (final e in f.entries)
          if (e.key.startsWith('answer:'))
            e.key.substring(7): '${e.value}'
          else
            ?_answers[e.key]: e.key == 'minutes' ? '${numText(e.value as num)} دقیقه' : (e.value is num ? numText(e.value as num) : '${e.value}'),
      };
      if (answers.isEmpty) throw _notHere;
      return _profile(answers);

    case 'edit_memory':
      return (doc: 'memory', edit: (doc, stamp) => _memory(map(doc), a, stamp));

    case 'edit_place':
      return _place(a);

    case 'edit_health':
      return (doc: 'health', edit: (doc, stamp) => _health(map(doc), a, stamp, day));

    case 'edit_quit_plan':
      return (doc: 'habits', edit: (doc, _) => _quit(map(doc), a, day));

    case 'set_reminders':
      return _reminders(a);

    case 'set_sharing':
      if ((f['partner'] == null) != (f['partner_on'] == null)) throw _no('bad_partner', 'نام هم‌تمرینی را بنویسید.');
      return (
        doc: 'settings',
        edit: (doc, _) {
          Sharing.change(map(doc), {'board': f['board'], 'bodyFat': f['body_fat'], 'weightChange': f['weight_change']});
          final p = partner;
          if (p != null && !Sharing.setPartner(map(doc), p.typed, p.to, on: f['partner_on'] == true)) {
            throw _no('too_many', 'بیشتر از ${Sharing.maxPartners} هم‌تمرینی نمی‌شود؛ اول یکی را خاموش کنید.');
          }
        },
      );
  }
  throw _notHere;
}

ServerEdit _profile(Map<String, String> answers) => (
      doc: 'memory',
      edit: (doc, _) {
        final m = doc as Map<String, Object?>;
        final profile = {...(m['profile'] as Map?) ?? const {}};
        answers.forEach((k, v) => v.trim().isEmpty ? profile.remove(k) : profile[k] = v.trim());
        m['profile'] = profile;
      },
    );

ServerEdit _log(CoachAction a, String day, DateTime Function(String day, String time) utc) {
  final kind = a.field<String>('kind'), key = a.field<String>('key') ?? '', value = a.field<num>('value'), note = a.field<String>('note');
  final time = a.field<String>('time') ?? '';
  final date = a.date.isEmpty ? day : a.date;
  // What happened cannot be later than now.
  String moment(Stamp s) {
    final at = time.isEmpty ? null : utc(date, time);
    return at == null || at.isAfter(DateTime.parse(s.at)) ? s.at : at.toIso8601String();
  }

  Map<String, Object?> habitDay(Object doc) {
    final h = doc as Map<String, Object?>;
    final days = h['days'] = <String, Object?>{...((h['days'] as Map?) ?? const {}).cast<String, Object?>()};
    return days[date] = <String, Object?>{...((days[date] as Map?) ?? const {}).cast<String, Object?>()};
  }

  switch (kind) {
    case 'checkin':
      return (
        doc: 'checkins',
        edit: (doc, stamp) => changeCheckin(doc as List<Object?>, date, stamp.at, {
              if (value != null)
                if (key.startsWith('pain_')) 'pain': {key.substring(5): value} else _checkinKeys[key] ?? key: value,
              'note': ?note,
            }),
      );
    case 'habit' || 'cigarette':
      return (
        doc: 'habits',
        edit: (doc, stamp) {
          final d = habitDay(doc), name = kind == 'cigarette' ? 'cig' : key;
          d[name] = min(200, ((d[name] as num?) ?? 0) + value!);
          if (note != null && note.isNotEmpty) d['note'] = note;
          // Of an earlier day without a time it is not known when it was.
          if (kind != 'cigarette' || (date != day && time.isEmpty)) return;
          final at = moment(stamp);
          bool later(Object? old) => DateTime.tryParse('$old')?.isBefore(DateTime.parse(at)) ?? true;
          if (later(d['lastCig'])) d['lastCig'] = at;
          if (later((doc as Map)['lastCig'])) doc['lastCig'] = at;
        },
      );
    case 'craving':
      return (
        doc: 'habits',
        edit: (doc, stamp) {
          final d = habitDay(doc);
          d['cravings'] = [
            ...(d['cravings'] as List?) ?? const [],
            {'id': stamp.id, 'at': moment(stamp), 'level': value, 'trigger': '', 'smoked': false, if (note != null && note.isNotEmpty) 'note': note},
          ];
        },
      );
    case 'test':
      final (_, name, unit) = Coach.fitnessTests.firstWhere((t) => t.$1 == key, orElse: () => throw _notHere);
      return (
        doc: 'reports',
        edit: (doc, stamp) {
          final r = doc as Map<String, Object?>;
          r['tests'] = [
            ...(r['tests'] as List?) ?? const [],
            {
              'id': stamp.id,
              'date': date,
              'items': [
                {'key': key, 'name': name, 'value': value, 'unit': unit},
              ],
            },
          ];
        },
      );
  }
  throw _notHere;
}

const _checkinKeys = {'sleep_hours': 'sleepH', 'sleep_quality': 'sleepQ'};

/// Writes only the given [fields] into the check-in of [date]: a null takes one out, what is not named stays. `pain` as
/// a map changes single areas (0 = no pain any more), as a list it replaces them. Returns the check-in.
Map<String, Object?> changeCheckin(List<Object?> list, String date, String at, Map<String, Object?> fields) {
  final i = list.indexWhere((c) => c is Map && c['date'] == date);
  final entry = <String, Object?>{
    'date': date,
    ...i < 0 ? <String, Object?>{'pain': <Object?>[], 'note': '', 'shots': <Object?>[]} : (list[i] as Map).cast<String, Object?>(),
    'at': at,
  };
  for (final MapEntry(:key, :value) in fields.entries) {
    if (key == 'pain' && value is Map) {
      final pain = [...(entry['pain'] as List?) ?? const []];
      for (final p in value.entries) {
        final at = pain.indexWhere((x) => x is Map && x['area'] == p.key);
        if (p.value == 0) {
          if (at >= 0) pain.removeAt(at);
        } else if (at >= 0) {
          pain[at] = {...pain[at] as Map, 'level': p.value};
        } else {
          pain.add({'area': p.key, 'level': p.value, 'note': ''});
        }
      }
      entry['pain'] = pain;
    } else if (value == null) {
      const empty = <String, Object?>{'pain': <Object?>[], 'note': '', 'shots': <Object?>[]};
      empty.containsKey(key) ? entry[key] = empty[key] : entry.remove(key);
    } else {
      entry[key] = value;
    }
  }
  if (i >= 0) {
    list[i] = entry;
  } else {
    final next = list.indexWhere((c) => c is Map && '${c['date']}'.compareTo(date) > 0);
    list.insert(next < 0 ? list.length : next, entry);
  }
  return entry;
}

void _memory(Map<String, Object?> doc, CoachAction a, Stamp stamp) {
  final m = CoachMemory.fromJson(doc), text = a.field<String>('text')?.trim() ?? '', topic = a.field<String>('topic');
  final f = m.facts.where((x) => x.id == a.ref).firstOrNull;
  if (a.fields['do'] != 'add' && f == null) throw _missing;
  switch (a.fields['do']) {
    case 'add':
      m.add(topic ?? 'other', text, src: 'user', id: stamp.id);
    case 'change':
      f!
        ..text = text
        ..at = DateTime.parse(stamp.at);
      if (topic != null) f.cat = topic;
    case 'remove':
      m.facts.remove(f);
    case 'pin':
      f!.pinned = true;
    case 'unpin':
      f!.pinned = false;
  }
  doc['facts'] = m.toJson()['facts'];
}

ServerEdit _place(CoachAction a) {
  final f = a.fields;
  if (!const ['name', 'kind', 'missing', 'extra', 'note'].any(f.containsKey) || f['do'] == 'activate') throw _notHere;
  List<String> words(Object? v) => [for (final w in '${v ?? ''}'.split(RegExp(r'[,،\n]'))) if (w.trim().isNotEmpty) w.trim()];
  return (
    doc: 'gyms',
    edit: (doc, stamp) {
      final list = doc as List<Object?>;
      var i = list.indexWhere((g) => g is Map && g['id'] == a.ref);
      if (f['do'] == 'create') {
        final name = '${f['name']}'.trim();
        if (list.any((g) => g is Map && '${g['name']}'.trim().toLowerCase() == name.toLowerCase())) {
          throw _no('same_name', 'باشگاهی با این نام هست.', 409);
        }
        list.add(Gym(id: a.ref.isEmpty ? stamp.id : a.ref, name: name).toJson());
        i = list.length - 1;
      }
      if (i < 0) throw _missing;
      final g = <String, Object?>{...(list[i] as Map).cast<String, Object?>()};
      if (f['do'] == 'archive_equipment') {
        g['missing'] = {...(g['missing'] as List?) ?? const [], ...words(f['missing'])}.toList();
      } else {
        for (final k in const ['name', 'kind']) {
          if (f[k] != null) g[k] = '${f[k]}'.trim();
        }
        for (final k in const ['missing', 'extra']) {
          if (f[k] != null) g[k] = words(f[k]);
        }
        if (f['note'] != null) g['notes'] = '${f['note']}'.trim();
      }
      list[i] = g;
    },
  );
}

const _oldHealth = {'history': 'condition', 'medication': 'medicine', 'allergies': 'allergy', 'notes': 'note'};

/// New entries are records in `items`; the four free texts of the health page stay as they are. Nothing is erased:
/// what is over gets the day it ended.
void _health(Map<String, Object?> doc, CoachAction a, Stamp stamp, String day) {
  final f = a.fields, kind = f['kind'], what = f['do'];
  if (kind == 'blood_value') {
    final blood = [...(doc['blood'] as List?) ?? const []];
    final value = <String, Object?>{
      'name': ?f['text'],
      'value': ?f['value'],
      'unit': ?f['unit'],
      'range': ?f['range'],
    };
    if (what == 'add') {
      if (f['value'] == null) throw _no('no_value', 'مقدار آزمایش را بنویسید.');
      final date = f['date'] ?? (a.date.isEmpty ? day : a.date);
      blood.add({
        'id': stamp.id,
        'at': stamp.at,
        'date': date,
        'values': [
          {'unit': '', 'range': '', 'flag': 'unknown', ...value},
        ],
      });
    } else {
      final i = blood.indexWhere((b) => b is Map && b['id'] == a.ref);
      if (i < 0) throw _missing;
      if (what == 'end') throw _no('not_ended', 'نتیجه‌ی آزمایش تمام نمی‌شود؛ می‌توانید آن را اصلاح کنید.');
      final b = blood[i] as Map;
      blood[i] = {
        ...b,
        'date': ?f['date'],
        'values': [{...((b['values'] as List).first as Map), ...value}],
      };
    }
    doc['blood'] = blood;
    return;
  }
  if (f['value'] != null || f['unit'] != null || f['range'] != null) throw _notHere;
  final items = [...(doc['items'] as List?) ?? const []];
  final text = f['text'] is String ? (f['text'] as String).trim() : null, date = f['date'] ?? (a.date.isEmpty ? null : a.date);
  if (what == 'add') {
    items.add({'id': stamp.id, 'at': stamp.at, 'kind': kind, 'text': text, 'since': ?date});
  } else if (_oldHealth[a.ref] == kind) {
    final old = '${doc[a.ref] ?? ''}'.trim();
    if (old.isEmpty) throw _missing;
    if (what == 'end') {
      items.add({'id': stamp.id, 'at': stamp.at, 'kind': kind, 'text': old, 'ended': date ?? day, 'why': ?text});
      doc[a.ref] = '';
    } else {
      if (text == null) throw _notHere;
      doc[a.ref] = text;
    }
  } else {
    final i = items.indexWhere((x) => x is Map && x['id'] == a.ref && x['kind'] == kind);
    if (i < 0) throw _missing;
    items[i] = {
      ...items[i] as Map,
      if (what == 'end') ...{'ended': date ?? day, 'why': ?text} else ...{'text': ?text, 'since': ?date},
    };
  }
  if (items.isNotEmpty) doc['items'] = items;
}

void _quit(Map<String, Object?> doc, CoachAction a, String day) {
  final f = a.fields, old = doc['quit'], what = f['do'];
  if (what != 'start' && old is! Map) throw _missing;
  final fields = <String, Object?>{
    'method': ?f['method'],
    'quitDate': ?f['quit_date'],
    'perDay': ?(f['per_day'] as num?)?.toDouble(),
    'target': ?(f['daily_limit'] as num?)?.toDouble(),
    'packPrice': ?(f['pack_price'] as num?)?.toDouble(),
    'perPack': ?(f['per_pack'] as num?)?.toInt(),
    'triggers': ?f['triggers'],
    'why': ?f['why'],
  };
  doc['quit'] = switch (what) {
    'stop' => {...old as Map, 'active': false},
    'resume' => {...old as Map, 'active': true},
    // Single fields: the days already done keep counting.
    'change' => {...old as Map, ...fields},
    _ => {'active': true, 'started': day, 'perDay': 0.0, 'packPrice': 0.0, 'perPack': 20, 'kind': 'cigarette', ...fields},
  };
}

ServerEdit _reminders(CoachAction a) {
  final f = a.fields, kind = f['kind'] as String, on = f['on'];
  final d = Coach.defaultReminders;
  final change = <String, Object?>{}, used = {'kind', 'on'};
  Object? take(String k) {
    used.add(k);
    return f[k];
  }

  void clock(String key) {
    final time = take('time');
    if (on == false) {
      change[key] = '';
    } else if (time != null) {
      change[key] = time;
    } else if (on == true) {
      change[key] = null; // the usual time, when there is none
    }
  }

  void number(String key, Object? v) {
    if (on == false) {
      change[key] = 0;
    } else if (v is num) {
      change[key] = v.toInt();
    } else if (on == true) {
      change[key] = null;
    }
  }

  switch (kind) {
    case 'checkin':
      clock('checkin');
    case 'training':
      final slot = take('slot');
      if (slot == 'am' || slot == 'pm') {
        clock('$slot');
      } else if (take('time') == null) {
        clock('am');
        clock('pm');
      } else {
        clock('pm'); // a day with one session is reminded in the evening
      }
    case 'meals' || 'smoking' || 'tests':
      if (on is bool) change[kind] = on;
    case 'water':
      number('waterEvery', take('every'));
      if (take('from') case final v?) change['waterFrom'] = v;
      if (take('to') case final v?) change['waterTo'] = v;
    case 'sleep':
      clock('bedtime');
    case 'missed':
      clock('missed');
    case 'report':
      clock('reportAt');
      if (take('day') case final String v) change['reportDay'] = const ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'].indexOf(v) + 1;
    case 'blood':
      number('bloodMonths', take('months'));
  }
  // Recap, evening round-up, quiet hours and own texts do not exist yet: better a clear no than a yes that does nothing.
  if (change.isEmpty || a.ref.isNotEmpty || f.keys.any((k) => !used.contains(k))) {
    throw _no('not_yet', 'این یادآور هنوز از اینجا تنظیم نمی‌شود.');
  }
  return (
    doc: 'push',
    edit: (doc, _) {
      final p = doc as Map<String, Object?>;
      final r = <String, Object?>{...((p['reminders'] as Map?) ?? const {}).cast<String, Object?>()};
      change.forEach((k, v) {
        final now = r[k] ?? d[k];
        r[k] = v ?? (now == '' || now == 0 ? d[k] : now);
      });
      p['reminders'] = r;
    },
  );
}
