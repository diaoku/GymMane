import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gymmane_server/gymmane_server.dart';
import 'package:gymmane_server/src/coach/context.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late StateStore state;
  late MediaFiles media;
  late FakeProvider fake;

  /// The coach of the admin, with a monthly cap: without one no call is made (see ai_access_test).
  Coach make({CoachKeys keys = const CoachKeys(anthropic: 'test-key'), PartnerNotes? partner, String person = 'Ali', String? dir}) {
    dir ??= tmp.path;
    final file = File('$dir/ai.json');
    if (!file.existsSync()) {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode({
        'people': {
          AiAccess.solo: {'cap': 1000000, 'currency': keys.anthropic == null ? 'IRT' : 'USD'},
        },
      }));
    }
    return Coach(
      store: CoachStore(dir),
      state: state,
      media: media,
      access: AiSeat(AiAccess(dir, keys), AiAccess.solo),
      partnerNotes: partner,
      person: person,
      providerFor: (_, _) => fake,
    );
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('coach');
    state = StateStore(tmp.path);
    await state.open();
    media = MediaFiles('${tmp.path}/media');
    await media.open();
    await state.write(jsonEncode({
      'units': 'kg',
      'profile': {'name': 'Ali', 'h': 180, 'w': 82},
      'sessions': [
        {
          'd': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
          'dur': 3600,
          'ex': [
            {
              'id': 'squat',
              'n': 'Barbell Back Squat',
              'p': 'quads',
              's': [
                {'r': 8, 'w': 100, 'e': 8},
                {'r': 8, 'w': 100, 'e': 8.5},
              ],
            },
          ],
        },
      ],
      'bodyweight': [
        {'d': DateTime.now().toIso8601String(), 'kg': 82.4},
      ],
    }));
    fake = FakeProvider((r) => jsonEncode({
          'reply_fa': 'باشه، حواسم به زانوت هست.',
          'actions': ['update_today'],
          'red_flag': '',
          'memory': {
            'add': [
              {'cat': 'injury', 'text': 'زانوی چپ در لانج درد می‌گیرد'},
            ],
            'update': [],
            'remove': [],
          },
          'gyms': [
            {'name': 'Gym B', 'missing_add': ['Hack squat'], 'missing_remove': [], 'extra_add': [], 'note': ''},
          ],
        }));
  });

  tearDown(() => tmp.delete(recursive: true));

  test('chat stores memory and gym facts and sends them on the next call', () async {
    final coach = make();
    await coach.open();
    final out = await coach.chat('زانوی چپم موقع لانج درد میکنه، هاک باشگاه B هم خرابه');
    expect(out['reply_fa'], contains('زانو'));
    final memory = await coach.memory();
    expect((memory['facts'] as List).single['text'], contains('زانوی چپ'));
    final gyms = await coach.gyms();
    expect((gyms.single as Map)['missing'], ['Hack squat']);

    await coach.chat('امروز چی کار کنم؟');
    final second = fake.seen.last;
    expect(second.stableContext, contains('زانوی چپ'));
    expect(second.stableContext, contains('missing: Hack squat'));
    expect(second.messages.first.role, 'user');
    expect(second.messages.last.text, contains('Barbell Back Squat'));
    expect((await coach.chatLog()).length, 4);
  });

  test('same fact is not stored twice', () async {
    final coach = make();
    await coach.open();
    await coach.chat('a');
    await coach.chat('b');
    expect(((await coach.memory())['facts'] as List).length, 1);
  });

  test('no key gives a clear error and never calls the model', () async {
    final coach = make(keys: const CoachKeys());
    await coach.open();
    expect(() => coach.chat('hi'), throwsA(isA<CoachError>().having((e) => e.code, 'code', 'no_key')));
    expect(fake.seen, isEmpty);
  });

  test('stored keys are never returned to the browser', () async {
    final coach = make(keys: const CoachKeys());
    await coach.open();
    final pub = await coach.updateSettings({
      'provider': 'anthropic',
      'keys': {'anthropic': 'sk-secret'},
      'budgetUsd': 10,
    });
    expect(jsonEncode(pub), isNot(contains('sk-secret')));
    expect((pub['providers'] as Map)['anthropic']['hasKey'], true);
    await coach.chat('hi');
    expect(fake.seen, hasLength(1));
  });

  test('budget stops calls once the month is spent', () async {
    final coach = make();
    await coach.open();
    await coach.updateSettings({'budgetUsd': 0.0000001});
    await coach.chat('first');
    expect(() => coach.chat('second'), throwsA(isA<CoachError>().having((e) => e.code, 'code', 'budget')));
  });

  test('photos need consent', () async {
    final coach = make();
    await coach.open();
    await media.write('front.jpg', [0xff, 0xd8, 0xff]);
    expect(() => coach.bodyAnalysis({'front': 'front.jpg'}), throwsA(isA<CoachError>().having((e) => e.code, 'code', 'consent')));
    expect(fake.seen, isEmpty);
  });

  test('one check-in per day, the newest wins', () async {
    final coach = make();
    await coach.open();
    await coach.checkin({'weight': 82, 'energy': 4});
    await coach.checkin({'weight': 81.8, 'energy': 7, 'pain': [{'area': 'knee_l', 'level': 3}]});
    final list = await coach.store.readList('checkins');
    expect(list, hasLength(1));
    expect((list.single as Map)['energy'], 7);
    expect((await coach.todayCheckin())!['weight'], 81.8);
  });

  test('week plan is saved and its days reach the next prompt', () async {
    fake = FakeProvider((r) => jsonEncode({
          'summary_fa': 'هفته‌ی حجم',
          'focus_fa': '',
          'deload': false,
          'days': [
            {
              'weekday': DateTime.now().weekday,
              'title': 'پا',
              'type': 'strength',
              'duration_min': 70,
              'routine_name': 'Legs A',
              'warmup_fa': '',
              'exercises': [
                {
                  'name': 'Barbell Back Squat',
                  'name_fa': 'اسکات',
                  'category': 'strength',
                  'sets': [
                    {'reps': 8, 'reps_max': 10, 'weight_kg': 102.5, 'rpe': 8, 'sec': 0, 'kind': 'normal'},
                  ],
                  'rest_sec': 150,
                  'tempo': '',
                  'cue_fa': '',
                  'alt': '',
                },
              ],
              'cardio': [],
              'cooldown_fa': '',
              'notes_fa': '',
            },
          ],
          'nutrition': {'kcal': 2800, 'protein_g': 170, 'carbs_g': 320, 'fat_g': 80, 'water_l': 3.5, 'notes_fa': ''},
          'red_flag': '',
          'memory': {'add': [], 'update': [], 'remove': []},
          'gyms': [],
        }));
    final coach = make();
    await coach.open();
    await coach.newWeek(note: 'هفته‌ی بعد سفرم');
    expect(fake.seen.first.messages.last.text, contains('هفته‌ی بعد سفرم'));
    expect(fake.seen[1].system, contains('senior strength'), reason: 'a second model reviews the plan');
    final plans = await coach.plans();
    expect((plans['week'] as Map)['summary_fa'], 'هفته‌ی حجم');
    await coach.chat('x');
    expect(fake.seen.last.messages.last.text, contains('Barbell Back Squat 1x8-10 @102.5kg'));
  });

  test('a rejected plan goes back to the head coach with the fixes', () async {
    var calls = 0;
    fake = FakeProvider((r) {
      calls++;
      if (r.system.contains('senior strength')) {
        return jsonEncode({
          'approved': false,
          'score': 5,
          'must_fix': ['Remove lunges: left knee pain in memory'],
          'issues_fa': ['لانج با درد زانو'],
          'summary_fa': '',
        });
      }
      return jsonEncode({'summary_fa': 'v$calls', 'days': [], 'memory': {'add': [], 'update': [], 'remove': []}, 'gyms': []});
    });
    final coach = make();
    await coach.open();
    final out = await coach.newMeals();
    expect(fake.seen, hasLength(3));
    expect(fake.seen.last.messages.last.text, contains('Remove lunges'));
    expect(((out['meals'] as Map)['review'] as Map)['fixed'], true);
    await coach.updateSettings({'review': false});
    await coach.newMeals();
    expect(fake.seen, hasLength(4));
  });

  test('jarvis usage is counted in toman', () async {
    final coach = make(keys: const CoachKeys(jarvis: 'k'));
    await coach.open();
    await coach.chat('x');
    final u = await coach.usage();
    expect(u['currency'], 'IRT');
    expect(u['toman'], greaterThan(0));
  });

  test('consultations: several threads, each one sees the others and the memory', () async {
    final coach = make();
    await coach.open();
    final a = await coach.chat('برنامه‌ی کاهش وزن برای عروسی ماه بعد');
    final t2 = await coach.newThread(title: 'مکمل‌ها');
    await coach.chat('کراتین بخورم؟', threadId: '${t2['id']}');
    final last = fake.seen.last.messages.last.text;
    expect(last, contains('Other conversations'));
    expect(last, contains('عروسی'));
    expect(fake.seen.last.stableContext, contains('زانوی چپ'), reason: 'memory from the first thread');
    final list = await coach.threads();
    expect(list, hasLength(2));
    expect(list.firstWhere((t) => t['id'] == a['threadId'])['title'], startsWith('برنامه‌ی کاهش وزن'));
    await coach.deleteThread('${t2['id']}');
    expect(await coach.threads(), hasLength(1));
  });

  test('long conversations are folded into a summary, nothing is lost', () async {
    final coach = make();
    await coach.open();
    fake = FakeProvider((r) => r.messages.last.text.contains('Summarise')
        ? jsonEncode({'title_fa': '', 'summary_fa': 'خلاصه‌ی قبلی', 'memory': {'add': [], 'update': [], 'remove': []}})
        : jsonEncode({'reply_fa': 'ok', 'actions': [], 'red_flag': '', 'memory': {'add': [], 'update': [], 'remove': []}, 'gyms': []}));
    String? id;
    for (var i = 0; i < 21; i++) {
      id = (await coach.chat('پیام $i', threadId: id))['threadId'] as String;
    }
    final t = await coach.thread(id!);
    expect(t['summary'], 'خلاصه‌ی قبلی');
    expect((t['messages'] as List).length, lessThanOrEqualTo(24));
    expect((t['messages'] as List).length + (t['archived'] as List).length, 42);
    await coach.chat('بعدی', threadId: id);
    expect(fake.seen.last.messages.last.text, contains('خلاصه‌ی قبلی'));
  });

  test('a lift that stopped improving is reported as stalled', () async {
    final now = DateTime.now();
    Map<String, Object?> session(int daysAgo, double kg) => {
          'd': now.subtract(Duration(days: daysAgo)).toIso8601String(),
          'dur': 3600,
          'ex': [
            {
              'id': 'bench',
              'n': 'Barbell Bench Press',
              'p': 'chest',
              's': [
                {'r': 5, 'w': kg},
              ],
            },
          ],
        };
    await state.write(jsonEncode({
      'sessions': [session(40, 90), session(30, 100), session(18, 97.5), session(10, 100), session(3, 97.5)],
    }));
    final coach = make();
    await coach.open();
    final stalls = await coach.stalls();
    expect(stalls.single['name'], 'Barbell Bench Press');
    await coach.chat('x');
    expect(fake.seen.last.messages.last.text, contains('Stalled lifts'));
  });

  test('the coach sees what was eaten and drunk in the app', () async {
    final now = DateTime.now();
    await state.write(jsonEncode({
      'nutrition': {
        'log': [
          {'id': 'a', 'at': now.toIso8601String(), 'ml': 'lunch', 'n': 'قرمه سبزی', 'g': 200, 'm': {'k': 300, 'p': 20, 'c': 10, 'f': 18}},
          {'id': 'b', 'at': now.toIso8601String(), 'ml': 'lunch', 'n': 'برنج', 'x': 2, 'g': 150, 'm': {'k': 200, 'p': 4, 'c': 45, 'f': 1}},
        ],
        'water': [
          {'at': now.toIso8601String(), 'ml': 750},
        ],
      },
    }));
    final coach = make();
    await coach.open();
    await coach.chat('امروز چطور خوردم؟');
    final text = fake.seen.last.messages.last.text;
    expect(text, contains('700 kcal'));
    expect(text, contains('water 0.8 L'));
    expect(text, contains('قرمه سبزی 200g'));
  });

  test('quitting smoking: plan, daily limit, counts, savings and its own consultation', () async {
    fake = FakeProvider((r) => r.messages.last.text.contains('smoking-cessation coach. Details')
        ? jsonEncode({
            'method_fa': 'زمان‌بندی', 'summary_fa': '', 'dependence_fa': '',
            'steps': [
              {'from_day': 1, 'to_day': 7, 'max_per_day': 10, 'interval_min': 90, 'rule_fa': ''},
              {'from_day': 8, 'to_day': 14, 'max_per_day': 5, 'interval_min': 180, 'rule_fa': ''},
            ],
            'triggers': [], 'craving_tools_fa': [], 'withdrawal': [], 'training_fa': '', 'weight_fa': '',
            'sleep_stress_fa': '', 'slip_fa': '', 'medical_fa': '',
            'memory': {'add': [{'cat': 'habit', 'text': 'ترک سیگار با روش زمان‌بندی'}], 'update': [], 'remove': []},
          })
        : jsonEncode({'reply_fa': 'ok', 'actions': [], 'red_flag': '', 'now_fa': ['آب بخور'], 'why_fa': '', 'breath_sec': 60,
            'memory': {'add': [], 'update': [], 'remove': []}, 'gyms': []}));
    final coach = make();
    await coach.open();
    await coach.startQuit({'method': 'schedule', 'perDay': 15, 'packPrice': 100000, 'perPack': 20,
        'quitDate': DateTime.now().subtract(const Duration(days: 2)).toIso8601String()});
    await coach.logHabit({'cig': 1});
    await coach.logHabit({'cig': 1, 'caffeine': 2});
    final h = await coach.habits();
    final today = Coach.quitToday(h, DateTime.now());
    expect(today['max'], 10);
    expect(today['interval'], 90);
    expect(today['smoked'], 2);
    expect(today['nextAllowed'], isNotNull);
    final stats = Coach.quitStats(h, DateTime.now());
    expect(stats['avoided'], greaterThan(20));
    expect(stats['saved'], greaterThan(100000));
    final tip = await coach.craving(level: 8, trigger: 'بعد از چای');
    expect(tip['now_fa'], ['آب بخور']);
    final t = await coach.newThread(title: 'مشاوره‌ی ترک سیگار', topic: 'smoking');
    await coach.chat('امروز سخت بود', threadId: '${t['id']}');
    final text = fake.seen.last.messages.last.text;
    expect(text, contains('Quit-smoking status'));
    expect(text, contains('dedicated quit-smoking consultation'));
    expect(text, contains('cigarettes 2'));
    expect(text, contains('بعد از چای'));
    expect(fake.seen.last.stableContext, contains('ترک سیگار با روش زمان‌بندی'));
  });

  test('food from words goes through the meals model', () async {
    fake = FakeProvider((r) => jsonEncode({'title_fa': '', 'items': [], 'confidence': 'medium', 'note_fa': '',
        'memory': {'add': [], 'update': [], 'remove': []}}));
    final coach = make(keys: const CoachKeys(jarvis: 'k'));
    await coach.open();
    await coach.mealText('ناهار یه بشقاب قرمه سبزی با برنج و ماست');
    expect(fake.seen.single.model, 'GPT_3_1_ASTRA');
    expect(fake.seen.single.messages.last.text, contains('قرمه سبزی'));
  });

  test('partner note is shared only when both opted in', () async {
    final other = make(person: 'Reza', dir: '${tmp.path}/reza');
    await other.open();
    final me = make(partner: (self) => other.shareNote());
    await me.open();
    await me.updateSettings({'sharePartner': true});
    await me.chat('x');
    expect(fake.seen.last.messages.last.text, isNot(contains('Training partner')));
    await other.updateSettings({'sharePartner': true});
    await me.chat('y');
    expect(fake.seen.last.messages.last.text, contains('Reza — this week'));
  });

  test('allergies and notes from the health page reach the AI', () async {
    final coach = make();
    await coach.open();
    await coach.updateHealth({'allergies': 'بادام‌زمینی', 'notes': 'فشار خون پایین'});
    await coach.chat('شام چی بخورم؟');
    final text = fake.seen.last.messages.last.text;
    expect(text, contains('Allergies and intolerances (never suggest these foods or supplements): بادام‌زمینی'));
    expect(text, contains('Health notes: فشار خون پایین'));
  });

  test('requests without the full context still carry the allergies', () async {
    final coach = make();
    await coach.open();
    await coach.mealText('یک کاسه ماست');
    expect(fake.seen.last.messages.last.text, isNot(contains('Allergies')));
    await coach.updateHealth({'allergies': 'بادام'});
    await coach.craving(level: 7);
    expect(fake.seen.last.messages.last.text, contains('never suggest these foods or supplements): بادام'));
    await coach.bloodTest(text: 'Ferritin 12');
    expect(fake.seen.last.messages.last.text, contains('بادام'));
  });

  test('morning and evening adjusted at the same time are both kept', () async {
    final gates = {'am': Completer<String>(), 'pm': Completer<String>()};
    fake = FakeProvider((r) => gates[r.messages.last.text.contains('Use slot "am"') ? 'am' : 'pm']!.future);
    final coach = make();
    await coach.open();
    final am = coach.adjustToday(slot: 'am'), pm = coach.adjustToday(slot: 'pm');
    // The price of each call is written to the disk before it starts, so count time, not turns of the event loop.
    for (var i = 0; i < 1000 && fake.seen.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(fake.seen.length, 2);
    gates['pm']!.complete('{"day":{"title":"pm"}}');
    await pm;
    gates['am']!.complete('{"day":{"title":"am"}}');
    final out = await am;
    expect(((out['today'] as Map)['sessions'] as Map).keys, unorderedEquals(['am', 'pm']));
    expect((((await coach.plans())['today'] as Map)['sessions'] as Map).keys, unorderedEquals(['am', 'pm']));
  });

  test('several weighings on one day are one point of the trend', () {
    CoachContext ctx(List<(String, double)> weights) => CoachContext(
          state: {
            'bodyweight': [for (final (d, kg) in weights) {'d': d, 'kg': kg}],
          },
          checkins: const [],
          health: const {},
          plans: const {},
          now: DateTime(2026, 12, 22, 22),
        );
    const today = [('2026-12-22T08:00:00', 80.0), ('2026-12-22T08:10:00', 80.0), ('2026-12-22T20:00:00', 81.0), ('2026-12-22T21:00:00', 81.0)];
    expect(ctx(today).weightRate(), isNull);
    // The newest one of the day counts, in whatever order they are stored.
    const before = [('2026-12-01T23:00:00', 79.0), ('2026-12-08T20:00:00', 80.0), ('2026-12-15T20:00:00', 81.0)];
    expect(ctx([...before, ('2026-12-22T20:00:00', 82.0), ('2026-12-22T07:00:00', 75.0)]).weightRate(), closeTo(1, 0.02));
  });

  test('food after midnight belongs to the day of the app in the AI context too', () {
    final text = CoachContext(
      state: {
        'dayCutoff': 4,
        'nutrition': {
          'log': [
            {'at': '2026-12-21T20:00:00.000', 'ml': 'dinner', 'n': 'rice', 'm': {'k': 300}},
            {'at': '2026-12-22T00:30:00.000', 'ml': 'snacks', 'n': 'milk', 'm': {'k': 150}},
          ],
          'water': [
            {'at': '2026-12-22T00:40:00.000', 'ml': 500},
          ],
        },
      },
      checkins: const [],
      health: const {},
      plans: const {},
      now: DateTime(2026, 12, 21, 23, 59),
    ).render(full: false);
    expect(text, contains('- 2026-12-21: 450 kcal'));
    expect(text, contains('water 0.5 L'));
    expect(text, contains('00:30 milk'));
    expect(text, isNot(contains('- 2026-12-22:')));

    // A chat at 00:50 sends no date: the evening is still listed, under its own date.
    final chat = CoachContext(
      state: {
        'dayCutoff': 4,
        'nutrition': {
          'log': [
            {'at': '2026-12-22T00:30:00.000', 'ml': 'snacks', 'n': 'milk', 'm': {'k': 150}},
          ],
        },
      },
      checkins: const [],
      health: const {},
      plans: const {},
      now: DateTime(2026, 12, 22, 0, 50),
    ).render(full: false);
    expect(chat, contains('2026-12-21, item by item: 00:30 milk'));
    expect(chat, contains('before 04:00 count for the day before'));
  });

  test('a weighing saved in the app and in the check-in counts once', () {
    final now = DateTime(2026, 12, 22, 9);
    String day(int ago) => DateTime(2026, 12, 22 - ago).toIso8601String().substring(0, 10);
    CoachContext ctx(List<Object?> checkins, {int cutoff = 0, String clock = '08:00:00'}) => CoachContext(
          state: {
            'dayCutoff': cutoff,
            'bodyweight': [
              for (final (ago, kg) in [(14, 80.0), (7, 81.0), (0, 82.0)]) {'d': '${day(ago)}T$clock', 'kg': kg},
            ],
          },
          checkins: checkins,
          health: const {},
          plans: const {},
          now: now,
        );
    final same = [for (final (ago, kg) in [(14, 80.0), (7, 81.0), (0, 82.0)]) {'date': day(ago), 'weight': kg}];
    expect(ctx(same).weightRate(), isNull, reason: 'three weighings are too few, however often they are stored');
    expect(ctx([...same, {'date': day(10), 'weight': 80.6}]).weightRate(), closeTo(1, 0.05));
    // Weighed at 01:00 with the day starting at 04:00: the check-in carries the day before.
    final late = [for (final (ago, kg) in [(15, 80.0), (8, 81.0), (1, 82.0)]) {'date': day(ago), 'weight': kg}];
    expect(ctx(late, cutoff: 4, clock: '01:00:00').weightRate(), isNull);
  });

  test('readiness of an earlier day uses only the days before it as baseline', () {
    final checkins = [
      for (var d = 10; d <= 14; d++) {'date': '2026-12-$d', 'rhr': 50},
      {'date': '2026-12-15', 'rhr': 60},
      {'date': '2026-12-16', 'rhr': 90},
    ];
    Map<String, Object?> on(int d) => CoachContext(
        state: const {}, checkins: checkins, health: const {}, plans: const {}, now: DateTime(2026, 12, d, 12)).readiness();
    expect(on(15)['score'], 85, reason: '10 beats above the usual 50');
    expect(on(17), isEmpty);
  });

  test("today's adjustment follows the athlete's date", () async {
    final coach = make();
    await coach.open();
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final key = yesterday.toIso8601String().substring(0, 10);
    await coach.store.write('plans', <String, Object?>{
      'week': {
        'days': [
          for (var w = 1; w <= 7; w++) {'weekday': w, 'title': 'day-$w', 'type': 'strength'},
        ],
      },
    });
    await coach.checkin({'date': key, 'energy': 3});
    var out = await coach.adjustToday(date: key);
    expect((out['today'] as Map)['date'], key);
    var text = fake.seen.last.messages.last.text;
    expect(text, contains('# Today: $key'));
    expect(text, contains('"title":"day-${yesterday.weekday}"'));
    expect(text, isNot(contains('No check-in today.')));

    out = await coach.adjustToday();
    final now = DateTime.now();
    expect((out['today'] as Map)['date'], now.toIso8601String().substring(0, 10));
    text = fake.seen.last.messages.last.text;
    expect(text, contains('"title":"day-${now.weekday}"'));
    expect(text, contains('No check-in today.'));
  });

  test('server routes /api/coach for a signed-in person', () async {
    final server = GymManeServer(Config(
      port: 0,
      host: '127.0.0.1',
      dataDir: tmp.path,
      webDir: tmp.path,
      syncDir: null,
      password: null,
      keepDays: 3,
    ));
    await server.start();
    try {
      final client = HttpClient();
      final req = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/api/coach/status'));
      final res = await req.close();
      final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map;
      expect(res.statusCode, 200);
      expect((body['settings'] as Map)['provider'], 'jarvis');
      expect(((body['settings'] as Map)['models'] as Map)['review'], 'GEMINI_4_NEON');

      Future<Map> call(String method, String path, [Object? send]) async {
        final req = await client.openUrl(method, Uri.parse('http://127.0.0.1:${server.port}/api/coach/$path'));
        if (send != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(send));
        }
        final res = await req.close();
        expect(res.statusCode, 200, reason: path);
        return jsonDecode(await res.transform(utf8.decoder).join()) as Map;
      }

      final now = DateTime.now();
      final today = now.toIso8601String().substring(0, 10);
      final yesterday = now.subtract(const Duration(days: 1)).toIso8601String().substring(0, 10);
      await call('POST', 'checkin', {'date': yesterday, 'energy': 2});
      expect((await call('GET', 'status'))['checkin'], isNull);
      final before = await call('GET', 'status?date=$yesterday');
      expect((before['checkin'] as Map)['energy'], 2);
      expect((before['readiness'] as Map)['score'], isNotNull);
      expect((await call('POST', 'checkin', {'energy': 8}))['date'], today, reason: 'an old client sends no date');
      expect((await call('POST', 'checkin', {'date': 'x', 'energy': 8}))['date'], today);
      for (final q in ['', '?date=', '?date=soon', '?date=2026-02-31', '?date=$today']) {
        expect(((await call('GET', 'status$q'))['checkin'] as Map)['energy'], 8, reason: 'status$q');
      }

      await call('PUT', 'health', {'allergies': 'میگو'});
      expect((await call('GET', 'health'))['allergies'], 'میگو');

      client.close();
    } finally {
      await server.stop();
    }
  });

  test('a steps challenge waits for the morning check-in before it breaks the streak', () async {
    final server = GymManeServer(Config(
        port: 0, host: '127.0.0.1', dataDir: tmp.path, webDir: tmp.path, syncDir: null, password: null, keepDays: 3, people: Config.parsePeople('ana')));
    await server.start();
    final client = HttpClient();
    try {
      Future<Map> call(String method, String path, [Object? send]) async {
        final req = await client.openUrl(method, Uri.parse('http://127.0.0.1:${server.port}/ana/api/coach/$path'));
        if (send != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(send));
        }
        final res = await req.close();
        expect(res.statusCode, 200, reason: path);
        return jsonDecode(await res.transform(utf8.decoder).join()) as Map;
      }

      final now = DateTime.now();
      String day(int ago) => DateTime(now.year, now.month, now.day - ago).toIso8601String().substring(0, 10);
      Future<(Object?, Object?)> standing() async {
        final c = ((await call('GET', 'challenges'))['list'] as List).single as Map;
        final me = (c['standings'] as List).single as Map;
        return (me['done'], me['streak']);
      }

      await call('POST', 'checkin', {'date': day(2), 'steps': 9000});
      await call('POST', 'checkin', {'date': day(1), 'steps': 9000});
      await call('POST', 'challenges', {'kind': 'steps', 'target': 8000, 'days': 10, 'start': day(3)});
      expect(await standing(), (2, 2), reason: "yesterday's steps are not known yet");
      await call('POST', 'checkin', {'date': day(0), 'steps': 9000});
      expect(await standing(), (3, 3));
      await call('POST', 'checkin', {'date': day(0), 'steps': 100});
      expect(await standing(), (2, 0));
    } finally {
      client.close();
      await server.stop();
    }
  });
}
