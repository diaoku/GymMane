import 'injury_rules.dart';
import 'move_loads.dart' show muscleIds;
import 'numbers.dart';
import 'set_text.dart';

/// Which part of the prompt describes an operation. [core] is always sent, the others when the talk is about them.
enum Topic { core, training, food, body, habits, health, settings, people }

/// `auto` may run at once with undo, `ask` always waits for a yes.
enum Mode { auto, ask }

/// Who carries it out.
enum Owner { app, server, both }

/// What must be unchanged since the proposal, besides the changed records themselves.
enum Watch {
  /// Status and injuries of the dates.
  day,

  /// The sessions of the dates.
  sessions,

  /// The sessions of the next seven days, for a change that moves work.
  week,

  /// The open workout.
  live,
}

enum FieldType { number, whole, choice, onOff, date, time, text, list, sets, tempo, ref, refs, plates, ramp }

/// One value an operation takes, with its limits.
class Field {
  const Field(this.type,
      {this.units = const [], this.min, this.max, this.orZero = false, this.values = const [], this.most, this.clear = false});

  const Field.number(num min, num max, {List<String> units = const [], bool orZero = false})
      : this(FieldType.number, min: min, max: max, units: units, orZero: orZero);

  const Field.whole(num min, num max, {List<String> units = const [], bool orZero = false})
      : this(FieldType.whole, min: min, max: max, units: units, orZero: orZero);

  const Field.choice(List<String> values) : this(FieldType.choice, values: values);

  const Field.text(int most, {bool clear = true}) : this(FieldType.text, most: most, clear: clear);

  const Field.list(List<String> values, {int most = 20}) : this(FieldType.list, values: values, most: most);

  final FieldType type;

  /// Units that may stand behind the number, the app's own first. Nothing is converted.
  final List<String> units;
  final num? min;
  final num? max;

  /// 0 is allowed too although it is below [min]; it switches the thing off.
  final bool orZero;
  final List<String> values;
  final int? most;

  /// Empty means "remove it".
  final bool clear;
}

/// How the `items` of an operation are read.
enum Items {
  none,

  /// Only `ref`.
  refs,

  /// Exercises: `n` or `ref`, with `sets`, `rest`, `tempo`, `grp`, `note`.
  exercises,

  /// Foods: `n` or `ref`, `amt`, `unit`, macros, `note`; `grp` is the meal where one list holds several.
  foods,

  /// Circuit steps: `n` or `ref`, `amt` seconds of work, `rest`.
  steps,
}

const itemKeys = {
  Items.none: <String>{},
  Items.refs: {'ref'},
  Items.exercises: {'n', 'ref', 'sets', 'rest', 'tempo', 'grp', 'note'},
  Items.foods: {'n', 'ref', 'amt', 'unit', 'kcal', 'p', 'c', 'fat', 'note', 'grp'},
  Items.steps: {'n', 'ref', 'amt', 'unit', 'rest'},
};

/// One operation of the catalogue.
class ActionRow {
  const ActionRow(this.op, this.topic, this.about,
      {this.mode = Mode.auto,
      this.owner = Owner.app,
      this.ref = false,
      this.date = false,
      this.to = false,
      this.scope = false,
      this.fields = const {},
      this.items = Items.none,
      this.maxItems = 20,
      this.choose = '',
      this.needs = const {},
      this.also = const {},
      this.touches = const {},
      this.watch = const {},
      this.pastDays = 0,
      this.futureDays = 60,
      this.forModel = true});

  final String op;
  final Topic topic;

  /// One short English line for the model.
  final String about;
  final Mode mode;
  final Owner owner;

  /// Whether these parts may be given at all.
  final bool ref;
  final bool date;
  final bool to;
  final bool scope;
  final Map<String, Field> fields;
  final Items items;
  final int maxItems;

  /// The field that decides what else is needed, such as `do` or `kind`.
  final String choose;

  /// What must be there, by the value of [choose]; the key `` is for every value. Names are fields, or `ref`,
  /// `date`, `scope`, `items`, `items2` (at least two), `a|b` (one of them), `any` (at least one other field).
  final Map<String, List<String>> needs;

  /// What else may stand beside a value of [choose]. A field that belongs to neither is refused, because it would
  /// be lost without a word. Creating something, and values with `any` or without needs, take every field.
  final Map<String, List<String>> also;

  /// Top-level keys of the app state it can change, side effects included. Only these are copied, compared and put
  /// back. Awards are left out: the app calculates them again.
  final Set<String> touches;
  final Set<Watch> watch;
  final int pastDays;
  final int futureDays;

  /// False for what only the app's own buttons may do.
  final bool forModel;
}

const _kg = ['kg', 'کیلو', 'کیلوگرم'];
const _g = ['g', 'گرم'];
const _ml = ['ml', 'سی سی', 'میلی لیتر'];
const _sec = ['s', 'sec', 'ثانیه'];
const _min = ['min', 'دقیقه'];
const _cm = ['cm', 'سانت', 'سانتی متر'];
const _h = ['h', 'ساعت'];
const _kcal = ['kcal', 'کالری', 'کیلوکالری'];

const weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
const equipmentNames = ['Barbell', 'Dumbbell', 'Cable', 'Machine', 'Bodyweight', 'Weighted', 'Band', 'Kettlebell', 'Rings', 'Other'];
const _setKinds = ['normal', 'warmup', 'drop', 'failure', 'restPause', 'cluster'];
const _onOff = Field(FieldType.onOff);
const _date = Field(FieldType.date);
const _time = Field(FieldType.time);
const _ref = Field(FieldType.ref);
const _refs = Field(FieldType.refs, most: 20);
const _note = Field.text(500);
const _name = Field.text(60, clear: false);
const _slot = Field.choice(['single', 'am', 'pm']);
const _rest = Field.whole(15, 600, units: _sec, orZero: true);
const _meal = Field.text(30, clear: false);

/// Keys that move together in the app's own calls. A dated session is a routine in the coach's group; unplanning a
/// routine reaches every plan; a logged or deleted workout moves the wave of its lifts and the level-up hints.
const _dated = {'planMoves', 'coachDays', 'routines', 'groupNames', 'collapsedGroups'};
const _week = {
  'weeklyPlan', 'planExtras', 'multiPlan', 'rotation', 'rotationIds', 'rotationNext', 'rotationRest', 'savedPlans', 'planId', //
};
const _history = {'sessions', 'progressRules', 'levelSeen', 'levelShown', 'levelStay'};

/// Lowest daily calories the coach may set; also the floor of the app's own proposal.
const calorieFloor = 1200;

const _nutrients = {
  'kcal': Field.whole(0, 9000, units: _kcal),
  'protein': Field.number(0, 600, units: _g),
  'carbs': Field.number(0, 1500, units: _g),
  'fat': Field.number(0, 500, units: _g),
};

/// Pages the assistant can offer.
const coachPages = [
  'today', 'food', 'training', 'coach', 'coach/week', 'coach/menu', 'coach/report', 'coach/health', 'coach/habits', //
  'coach/tests', 'coach/body', 'coach/memory', 'coach/changes', 'coach/injury', 'exercise', 'routine', 'history',
  'measures', 'notes', 'places', 'reminders', 'settings',
];

const memoryTopics = [
  'goal', 'injury', 'health', 'posture', 'gym', 'food', 'supplement', 'habit', 'schedule', 'preference', 'partner', //
  'progress', 'other',
];

/// The catalogue. What is not here cannot be done by the assistant.
const actionRows = <ActionRow>[
  ActionRow('set_day_status', Topic.core, 'status from date to `to`',
      date: true,
      to: true,
      fields: {'status': Field.choice(['normal', 'light', 'rest', 'sick', 'travel', 'injured']), 'note': Field.text(200)},
      needs: {'': ['date', 'status']},
      touches: {'dayStatus', 'daysOff', 'checkins'},
      watch: {Watch.day},
      pastDays: 366),
  ActionRow('set_plan_day', Topic.core, 'sessions of a date as refs; a move = two of these. Rest needs rest=yes',
      date: true,
      items: Items.refs,
      maxItems: 4,
      fields: {'rest': _onOff, 'reset': _onOff},
      needs: {'': ['date', 'items|rest|reset']},
      touches: _dated,
      watch: {Watch.day, Watch.sessions, Watch.week}),
  ActionRow('set_session', Topic.core, 'a whole session for one date with real sets and loads',
      ref: true,
      date: true,
      items: Items.exercises,
      fields: {'title': _name, 'minutes': Field.whole(5, 300, units: _min), 'slot': _slot, 'warmup': _note, 'cooldown': _note},
      needs: {'': ['date', 'items']},
      touches: _dated,
      watch: {Watch.day, Watch.sessions}),
  ActionRow('quick_session', Topic.core, 'local short or light version',
      ref: true,
      date: true,
      fields: {'mode': Field.choice(['light', 'minutes', 'ten_minutes']), 'minutes': Field.whole(10, 180, units: _min), 'slot': _slot},
      choose: 'mode',
      needs: {'': ['date', 'mode'], 'minutes': ['minutes']},
      touches: _dated,
      watch: {Watch.day, Watch.sessions},
      forModel: false),
  ActionRow('edit_session_exercise', Topic.core, 'ref = session, exercise = the one in it; scope date|always',
      ref: true,
      date: true,
      scope: true,
      items: Items.exercises,
      maxItems: 6,
      choose: 'do',
      fields: {
        'do': Field.choice(['add', 'replace', 'remove', 'sets', 'rest', 'tempo', 'note', 'move', 'superset', 'split', 'alternative', 'sides', 'ladder']),
        'exercise': _ref,
        'sets': Field(FieldType.sets),
        'rest': _rest,
        'tempo': Field(FieldType.tempo, clear: true),
        'note': _note,
        'position': Field.whole(1, 30),
        'on': _onOff,
      },
      needs: {
        '': ['ref', 'scope', 'do'],
        'add': ['items'],
        'replace': ['exercise', 'items'],
        'remove': ['exercise'],
        'sets': ['exercise', 'sets'],
        'rest': ['exercise', 'rest'],
        'tempo': ['exercise', 'tempo'],
        'note': ['exercise', 'note'],
        'move': ['exercise', 'position'],
        'superset': ['items2'],
        'split': ['exercise'],
        'alternative': ['exercise', 'items'],
        'sides': ['exercise', 'on'],
        'ladder': ['items2'],
      },
      also: {'add': ['position']},
      touches: _dated,
      watch: {Watch.day, Watch.sessions}),
  ActionRow('log_entry', Topic.core, 'record what happened; foods as items',
      owner: Owner.both,
      ref: true,
      date: true,
      items: Items.foods,
      maxItems: 30,
      choose: 'kind',
      fields: {
        'kind': Field.choice([
          'food', 'water', 'weight', 'measure', 'pressure', 'supplement', 'recovery', 'circuit', 'checkin', 'habit', //
          'cigarette', 'craving', 'test',
        ]),
        'time': _time,
        'meal': _meal,
        'key': Field.text(40, clear: false),
        // Its real limits come from [logValue].
        'value': Field.number(0, 100000),
        'low': Field.whole(30, 160),
        'pulse': Field.whole(25, 240),
        'left': Field.number(5, 300, units: _cm),
        'right': Field.number(5, 300, units: _cm),
        'rounds': Field.whole(1, 50),
        'note': _note,
      },
      needs: {
        '': ['date', 'kind'],
        'food': ['meal', 'items'],
        'water': ['value'],
        'weight': ['value'],
        'measure': ['key', 'value'],
        'pressure': ['value', 'low'],
        'supplement': ['ref'],
        'recovery': ['key', 'value'],
        'circuit': ['ref'],
        'checkin': ['key', 'value|note'],
        'habit': ['key', 'value'],
        'cigarette': ['value'],
        'craving': ['value'],
        'test': ['key', 'value'],
      },
      also: {
        '': ['time', 'note'],
        'measure': ['left', 'right'],
        'pressure': ['pulse'],
        'supplement': ['value'],
        'recovery': ['rounds'],
        'circuit': ['value', 'rounds'],
      },
      touches: {'nutrition', 'bodyweight', 'measures', 'recovery', 'profile', 'sessions'},
      pastDays: 366,
      futureDays: 0),
  ActionRow('fix_entry', Topic.core, 'correct one logged record',
      ref: true,
      date: true,
      fields: {
        'set': Field.whole(1, 30),
        'kind': Field.choice(_setKinds),
        'sets': Field(FieldType.sets),
        'reps': Field.whole(0, 999),
        'right_reps': Field.whole(0, 999),
        'weight': Field.number(0, 1000, units: _kg),
        'rpe': Field.number(1, 10),
        'seconds': Field.whole(1, 86400, units: _sec),
        'km': Field.number(0.01, 1000, units: ['km', 'کیلومتر']),
        'incline': Field.number(0, 40, units: ['%']),
        'value': Field.number(0, 100000),
        'low': Field.whole(30, 160),
        'pulse': Field.whole(25, 240),
        'time': _time,
        'meal': _meal,
        'title': _name,
        'amount': Field.number(0.01, 10000),
        ..._nutrients,
        'minutes': Field.whole(1, 600, units: _min),
        'stars': Field.number(0.5, 5),
        'sleep': Field.whole(1, 5),
        'energy': Field.whole(1, 5),
        'strain': Field.whole(1, 5),
        'hr_avg': Field.whole(30, 240),
        'hr_max': Field.whole(30, 240),
        'link': _ref,
        'note': _note,
      },
      needs: {'': ['ref', 'any|date']},
      touches: {..._history, 'nutrition', 'bodyweight', 'measures', 'recovery', 'profile'},
      pastDays: 366,
      futureDays: 0),
  ActionRow('open_page', Topic.core, 'offer a button to a page',
      fields: {'page': Field.choice(coachPages), 'item': _ref}, needs: {'': ['page']}),

  // ---------- training ----------
  ActionRow('log_past_workout', Topic.training, 'a finished workout that was not logged; ref = planned session',
      mode: Mode.ask,
      ref: true,
      date: true,
      items: Items.exercises,
      choose: 'how',
      fields: {
        'how': Field.choice(['as_planned', 'changed', 'small']),
        'time': _time,
        'minutes': Field.whole(1, 600, units: _min),
        'title': _name,
        'note': _note,
      },
      needs: {'': ['date', 'how'], 'as_planned': ['ref'], 'changed': ['items'], 'small': ['items|ref']},
      also: {'': ['time', 'minutes', 'title', 'note']},
      touches: {..._history, 'rotationNext', 'rotationRest'},
      watch: {Watch.sessions, Watch.live},
      pastDays: 366,
      futureDays: 0),
  ActionRow('edit_live_workout', Topic.training, 'the open workout, only sets not done; ref = exercise',
      ref: true,
      items: Items.exercises,
      maxItems: 6,
      choose: 'do',
      fields: {
        'do': Field.choice(['add', 'replace', 'remove', 'sets', 'weight', 'reps', 'rest', 'superset', 'split', 'drop']),
        'set': Field.whole(1, 30),
        'sets': Field(FieldType.sets),
        'weight': Field.number(0, 1000, units: _kg),
        'reps': Field.whole(1, 999),
        'rest': _rest,
      },
      needs: {
        '': ['do'],
        'add': ['items'],
        'replace': ['ref', 'items'],
        'remove': ['ref'],
        'sets': ['ref', 'sets'],
        'weight': ['ref', 'weight'],
        'reps': ['ref', 'reps'],
        'rest': ['ref', 'rest'],
        'superset': ['items2'],
        'split': ['ref'],
        'drop': ['ref', 'sets'],
      },
      also: {'weight': ['set'], 'reps': ['set'], 'drop': ['set']},
      touches: {'live'},
      watch: {Watch.live}),
  ActionRow('edit_routine', Topic.training, 'own routines',
      ref: true,
      items: Items.exercises,
      maxItems: 30,
      choose: 'do',
      fields: {
        'do': Field.choice(['create', 'rename', 'duplicate', 'archive', 'restore', 'group', 'colour', 'replace']),
        'name': _name,
        'group': Field.text(40),
        'colour': Field.whole(0, 30),
      },
      needs: {
        '': ['do'],
        'create': ['name', 'items'],
        'rename': ['ref', 'name'],
        'duplicate': ['ref'],
        'archive': ['ref'],
        'restore': ['ref'],
        'group': ['ref', 'group'],
        'colour': ['ref', 'colour'],
        'replace': ['ref', 'items'],
      },
      touches: {..._dated, ..._week}),
  ActionRow('set_week_plan', Topic.training, 'normal week: weekday = refs (comma) or rest',
      mode: Mode.ask,
      fields: {
        'mon': _refsOrRest, 'tue': _refsOrRest, 'wed': _refsOrRest, 'thu': _refsOrRest, 'fri': _refsOrRest, //
        'sat': _refsOrRest, 'sun': _refsOrRest,
        'rotation': _onOff,
        'order': _refs,
        'next': _ref,
        'save_as': _name,
        'use_plan': _ref,
      },
      needs: {'': ['any']},
      touches: {..._week, 'planMoves', 'coachDays'},
      watch: {Watch.week}),
  ActionRow('set_training_rules', Topic.training, 'progression, rests, deload; ref = one exercise, else general',
      ref: true,
      fields: {
        'progress': Field.choice(['off', 'manual', 'linear', 'double', 'volume', 'amrap', 'wave']),
        'auto_progress': Field.choice(['off', 'weight', 'reps']),
        'step': Field.number(0.25, 20, units: _kg),
        'low': Field.whole(1, 50),
        'high': Field.whole(2, 60),
        'work_sets': Field.whole(1, 10),
        'max_sets': Field.whole(2, 12),
        'fails': Field.whole(1, 6),
        'deload_percent': Field.whole(5, 30, units: ['%']),
        'max_rpe': Field.number(7, 9.5, orZero: true),
        'scheme': Field.choice(['straight', 'topSet', 'pyramid']),
        'drop_percent': Field.whole(5, 25, units: ['%']),
        'training_max': Field.number(1, 1000, units: _kg, orZero: true),
        'deload_every': Field(FieldType.whole, values: ['0', '4', '5', '6', '8']),
        'deload_from': _date,
        'rest_seconds': _rest,
        'mini_rest': Field.whole(5, 180, units: _sec, orZero: true),
        'change_rest': Field.whole(15, 900, units: _sec, orZero: true),
        'side_rest': Field.whole(5, 300, units: _sec, orZero: true),
        'effort': Field.choice(['off', 'rpe', 'rir']),
        'weight_step': Field(FieldType.number, units: _kg, values: ['0.5', '1', '1.25', '2', '2.5', '5']),
        'warmup': _onOff,
        'warmup_steps': Field(FieldType.ramp),
        'hold_step': Field(FieldType.whole, units: _sec, values: ['0', '5', '10', '15']),
        'rep_hold': Field(FieldType.whole, units: _sec, values: ['0', '2', '3', '5', '10']),
        'recovery_speed': Field.choice(['slow', 'normal', 'fast']),
      },
      needs: {'': ['any']},
      touches: {
        'progress', 'progressRules', 'autoProgress', 'exRest', 'rest', 'miniRest', 'changeRest', 'sideRest', 'rpe', //
        'effort', 'stepKg', 'stepLb', 'warmup', 'warmupRamp', 'holdStep', 'repHold', 'recoverySpeed', 'deload', 'deloadFrom',
      }),
  ActionRow('edit_exercise', Topic.training, 'own exercises, favourites, how an exercise is tracked',
      ref: true,
      choose: 'do',
      fields: {
        'do': Field.choice(['create', 'change', 'favourite', 'hide', 'never_suggest', 'tracking', 'secondary', 'units']),
        'name': _name,
        'name_en': _name,
        'muscle': Field.choice(muscleIds),
        'secondary': Field.list(muscleIds),
        'equipment': Field.choice(equipmentNames),
        'level': Field.choice(['Beginner', 'Intermediate', 'Advanced']),
        'steps': Field.text(2000),
        'mode': Field.choice(['weight', 'time', 'cardio']),
        'sides': _onOff,
        'pair': _onOff,
        'assisted': _onOff,
        'bodyweight': _onOff,
        'body_share': Field.whole(1, 100, units: ['%']),
        'reps_only': _onOff,
        'units': Field.choice(['kg', 'lb']),
        'distance': Field.choice(['km', 'mi']),
        'on': _onOff,
      },
      needs: {
        '': ['do'],
        'create': ['name', 'name_en', 'muscle', 'equipment'],
        'change': ['ref', 'any'],
        'favourite': ['ref', 'on'],
        'hide': ['ref', 'on'],
        'never_suggest': ['ref', 'on'],
        'tracking': ['ref', 'any'],
        'secondary': ['ref', 'secondary'],
        'units': ['ref', 'units|distance'],
      },
      touches: {
        'custom', 'detailedMuscles', 'favorites', 'archived', 'noSuggest', 'exMode', 'exSecondary', 'exUnits', 'exDist', 'eachSide', //
        'eachSideOff', 'pairOn', 'assisted', 'assistedOff', 'bodyOn', 'bodyOff', 'bodyShare', 'repsOnly', 'repsOnlyOff',
      }),
  ActionRow('edit_circuit', Topic.training, 'circuits and HIIT: items with amt = seconds of work, rest',
      ref: true,
      items: Items.steps,
      maxItems: 30,
      choose: 'do',
      fields: {
        'do': Field.choice(['create', 'change', 'archive', 'restore']),
        'name': _name,
        'rounds': Field.whole(1, 50),
        'round_rest': Field.whole(0, 3600, units: _sec),
      },
      needs: {'': ['do'], 'create': ['name', 'items'], 'change': ['ref', 'any|items'], 'archive': ['ref'], 'restore': ['ref']},
      touches: {'circuits'}),
  ActionRow('edit_place', Topic.training, 'gyms, homes and their equipment',
      owner: Owner.both,
      ref: true,
      choose: 'do',
      fields: {
        'do': Field.choice(['create', 'change', 'activate', 'archive_equipment']),
        'name': _name,
        'kind': Field.choice(['gym', 'home', 'travel']),
        'equipment': Field.list(equipmentNames),
        'plates': Field(FieldType.plates, clear: true),
        'bar': Field.number(1, 50, units: _kg, orZero: true),
        'dumbbells': Field(FieldType.list, min: 0.25, max: 150, most: 60, clear: true),
        'exercise': _ref,
        'stack': Field(FieldType.list, min: 0.25, max: 1000, most: 60, clear: true),
        'missing': Field.text(300),
        'extra': Field.text(300),
        'note': _note,
      },
      needs: {
        '': ['do'],
        'create': ['name', 'kind'],
        'change': ['ref', 'any'],
        'activate': ['ref'],
        'archive_equipment': ['ref', 'equipment|missing'],
      },
      touches: {'places', 'place', 'exPins', 'stacks', 'barKg', 'plateBar', 'customGear'}),

  // ---------- food ----------
  ActionRow('set_menu_meal', Topic.food, 'one meal of the menu; scope date|always',
      date: true,
      scope: true,
      items: Items.foods,
      fields: {'meal': _meal, 'factor': Field.number(0.25, 4), 'recipe': Field.text(2000)},
      needs: {'': ['date', 'scope', 'meal', 'items|factor']},
      touches: {'nutrition', 'mealDays'},
      watch: {Watch.day}),
  ActionRow('edit_own_menu', Topic.food, 'own meal plans; item.grp = meal',
      mode: Mode.ask,
      ref: true,
      items: Items.foods,
      maxItems: 60,
      choose: 'do',
      fields: {
        'do': Field.choice(['create', 'rename', 'archive', 'restore', 'replace', 'slots']),
        'name': _name,
        'days': Field.list(weekdays, most: 7),
        'meal': _meal,
      },
      needs: {
        '': ['do'],
        'create': ['name', 'items'],
        'rename': ['ref', 'name'],
        'archive': ['ref'],
        'restore': ['ref'],
        'replace': ['ref', 'items|days'],
        'slots': ['meal', 'name'],
      },
      also: {'replace': ['name']},
      touches: {'nutrition'}),
  ActionRow('set_targets', Topic.food, 'daily goals; automatic=yes goes back to the app\'s own',
      mode: Mode.ask,
      owner: Owner.both,
      fields: {
        'kcal': Field.whole(calorieFloor, 9000, units: _kcal),
        'protein': Field.whole(20, 600, units: _g),
        'carbs': Field.whole(20, 1500, units: _g),
        'fat': Field.whole(20, 500, units: _g),
        'water': Field.whole(500, 10000, units: _ml),
        'glass': Field.whole(50, 2000, units: _ml),
        'fiber': Field.whole(1, 200, units: _g),
        'sugar': Field.whole(1, 500, units: _g),
        'sodium': Field.whole(1, 20000, units: ['mg']),
        'iron': Field.whole(1, 200, units: ['mg'], orZero: true),
        'potassium': Field.whole(1, 20000, units: ['mg'], orZero: true),
        'rest_kcal': Field.whole(calorieFloor, 9000, units: _kcal),
        'rest_protein': Field.whole(20, 600, units: _g),
        'rest_carbs': Field.whole(20, 1500, units: _g),
        'rest_fat': Field.whole(20, 500, units: _g),
        'rest_same': _onOff,
        'add_burned': _onOff,
        'automatic': _onOff,
        'steps': Field.whole(1000, 50000),
        'weight_goal': Field.number(30, 250, units: _kg, orZero: true),
        'weight_aim': Field.choice(['lose', 'gain', 'hold']),
        'weekly_change': Field.number(-1, 1, units: _kg),
        'workouts_per_week': Field.whole(1, 14),
        'muscle_sets:*': Field.whole(0, 40),
        'lift_goal:*': Field.number(1, 1000, units: _kg, orZero: true),
        'lift_goal_date': _date,
      },
      needs: {'': ['any']},
      touches: {'nutrition', 'steps', 'profile', 'muscleGoal', 'muscleGoals', 'goals'}),
  ActionRow('edit_food_library', Topic.food, 'own foods, recipes, cooked batches',
      ref: true,
      items: Items.foods,
      maxItems: 40,
      choose: 'do',
      fields: {
        'kind': Field.choice(['food', 'recipe', 'batch']),
        'do': Field.choice(['create', 'change', 'archive', 'restore', 'favourite', 'group']),
        'name': _name,
        'serving': Field.text(40),
        'grams': Field.number(0.1, 5000, units: _g, orZero: true),
        'liquid': _onOff,
        ..._nutrients,
        'fiber': Field.number(0, 200, units: _g),
        'sugar': Field.number(0, 1000, units: _g),
        'sodium': Field.number(0, 50000, units: ['mg']),
        'iron': Field.number(0, 1000, units: ['mg']),
        'potassium': Field.number(0, 50000, units: ['mg']),
        'water': Field.whole(0, 5000, units: _ml),
        'cooked_yield': Field.number(0.1, 5, orZero: true),
        'category': Field.choice([
          'fruit', 'veg', 'meat', 'fish', 'egg', 'dairy', 'grain', 'bakery', 'legume', 'nut', 'oil', 'pantry', 'drink', //
          'sauce', 'spice',
        ]),
        'group': Field.text(40),
        'left': Field.number(0, 100000, units: _g),
        'portions': Field.whole(1, 100),
        'on': _onOff,
      },
      needs: {
        '': ['do', 'kind'],
        'create': ['name', 'items|kcal'],
        'change': ['ref', 'any|items'],
        'archive': ['ref'],
        'restore': ['ref'],
        'favourite': ['ref', 'on'],
        'group': ['ref', 'group'],
      },
      touches: {'nutrition'}),
  ActionRow('edit_supplement', Topic.food, 'supplements; no doses for medicines',
      ref: true,
      choose: 'do',
      fields: {
        'do': Field.choice(['create', 'change', 'archive', 'restore']),
        'name': _name,
        'dose': Field.text(60),
        'amount': Field.number(0.01, 100000, orZero: true),
        'unit': Field.choice(['capsule', 'pill', 'scoop', 'g', 'mg', 'ml', 'drop', 'iu', 'serving']),
        'time': Field(FieldType.time, clear: true),
        'days': Field(FieldType.list, values: weekdays, most: 7, clear: true),
        'every': Field.whole(1, 90),
        'from': _date,
        'until': Field(FieldType.date, clear: true),
        'stock': Field.number(0, 100000),
      },
      needs: {'': ['do'], 'create': ['name'], 'change': ['ref', 'any'], 'archive': ['ref'], 'restore': ['ref']},
      touches: {'nutrition'}),

  // ---------- body ----------
  ActionRow('delete_entry', Topic.body, 'remove 1 to 10 logged records, never photos',
      mode: Mode.ask,
      items: Items.refs,
      maxItems: 10,
      needs: {'': ['items']},
      touches: {..._history, 'nutrition', 'bodyweight', 'measures', 'recovery', 'profile'}),
  ActionRow('set_profile', Topic.body, 'fixed facts; a weighing is log_entry',
      owner: Owner.both,
      fields: {
        'name': _name,
        'height': Field.number(100, 250, units: _cm),
        'birth': _date,
        'sex': Field.choice(['male', 'female']),
        'activity': Field.number(1.2, 1.9),
        'level': Field.choice(['Beginner', 'Intermediate', 'Advanced']),
        'days_per_week': Field.whole(1, 14),
        'minutes': Field.whole(10, 300, units: _min),
        'times': Field.text(100),
        'tone': Field.choice(['friend', 'strict', 'polite']),
        'disliked': Field.text(500),
        'answer:*': Field.text(500),
      },
      needs: {'': ['any']},
      touches: {'profile'}),

  // ---------- habits ----------
  ActionRow('edit_quit_plan', Topic.habits, 'stop smoking; a new written plan is start_job',
      mode: Mode.ask,
      owner: Owner.server,
      choose: 'do',
      fields: {
        'do': Field.choice(['start', 'change', 'stop', 'resume']),
        'method': Field.choice(['cold', 'taper', 'schedule', 'situations', 'nrt', 'reduce']),
        'quit_date': _date,
        'per_day': Field.whole(0, 200),
        'daily_limit': Field.whole(0, 200),
        'pack_price': Field.whole(0, 100000000, units: ['toman', 'تومان']),
        'per_pack': Field.whole(1, 100),
        'triggers': Field.text(500),
        'why': Field.text(500),
      },
      needs: {'': ['do'], 'start': ['method', 'quit_date'], 'change': ['any']}),
  ActionRow('set_reminders', Topic.habits, 'when and which reminders',
      owner: Owner.server,
      choose: 'kind',
      fields: {
        'kind': Field.choice([
          'checkin', 'training', 'meals', 'water', 'supplements', 'sleep', 'missed', 'recap', 'evening', 'report', //
          'smoking', 'blood', 'tests', 'custom',
        ]),
        'on': _onOff,
        'slot': _slot,
        'time': _time,
        'every': Field.whole(1, 12, units: _h, orZero: true),
        'months': Field.whole(1, 24, orZero: true),
        'day': Field.choice(weekdays),
        'quiet_from': _time,
        'quiet_to': _time,
        'from': _time,
        'to': _time,
        'text': Field.text(200, clear: false),
        'date': _date,
        'days': Field.list(weekdays, most: 7),
      },
      needs: {'': ['kind', 'any'], 'custom': ['any']},
      ref: true),

  // ---------- health ----------
  ActionRow('set_injury', Topic.health, 'open injury; blocks come from the table, block adds exercises',
      ref: true,
      choose: 'do',
      fields: {
        'do': Field.choice(['open', 'update', 'close']),
        'area': Field.choice([
          'neck', 'shoulder', 'elbow', 'wrist', 'upper_back', 'lower_back', 'hip', 'knee', 'ankle', 'chest', 'hamstring', //
          'groin', 'other',
        ]),
        'side': Field.choice(['left', 'right', 'both']),
        'since': _date,
        'level': Field.choice(['mild', 'medium', 'strong']),
        'block': Field(FieldType.refs, most: 20, clear: true),
        'note': _note,
      },
      needs: {'': ['do'], 'open': ['area', 'level'], 'update': ['ref', 'any'], 'close': ['ref']},
      touches: {..._dated, 'injuries'},
      watch: {Watch.day, Watch.week}),
  ActionRow('edit_health', Topic.health, 'conditions, medicines, allergies, blood values; end keeps the history',
      mode: Mode.ask,
      owner: Owner.server,
      ref: true,
      choose: 'do',
      fields: {
        'kind': Field.choice(['condition', 'medicine', 'allergy', 'surgery', 'note', 'blood_value']),
        'do': Field.choice(['add', 'change', 'end']),
        'text': Field.text(1000, clear: false),
        'date': _date,
        'value': Field.number(0, 1000000),
        'unit': Field.text(20),
        'range': Field.text(40),
      },
      needs: {'': ['kind', 'do'], 'add': ['text'], 'change': ['ref', 'any'], 'end': ['ref']},
      also: {'add': ['date', 'value', 'unit', 'range'], 'end': ['date', 'text']}),
  ActionRow('edit_memory', Topic.health, 'facts the coach remembers',
      owner: Owner.server,
      ref: true,
      choose: 'do',
      fields: {
        'do': Field.choice(['add', 'change', 'remove', 'pin', 'unpin']),
        'text': Field.text(500, clear: false),
        'topic': Field.choice(memoryTopics),
      },
      needs: {
        '': ['do'],
        'add': ['text', 'topic'],
        'change': ['ref', 'text'],
        'remove': ['ref'],
        'pin': ['ref'],
        'unpin': ['ref'],
      },
      also: {'change': ['topic'], 'remove': ['topic']}),

  // ---------- settings ----------
  ActionRow('edit_note', Topic.settings, 'notes; attachments stay',
      ref: true,
      date: true,
      choose: 'do',
      fields: {
        'do': Field.choice(['create', 'change', 'pin', 'folder']),
        'title': Field.text(120),
        'text': Field.text(4000),
        'exercise': _ref,
        'kind': Field.choice(['note', 'plan', 'done', 'pain']),
        'folder': Field.text(60),
        'on': _onOff,
      },
      needs: {'': ['do'], 'create': ['title|text'], 'change': ['ref', 'any|date'], 'pin': ['ref', 'on'], 'folder': ['ref', 'folder']},
      touches: {'notes', 'noteFolders'},
      pastDays: 366),
  ActionRow('set_app_setting', Topic.settings, 'look and behaviour of the app',
      fields: {
        'theme': Field.choice(['system', 'dark', 'amoled', 'light']),
        'text_size': Field.choice(['small', 'normal', 'large']),
        'motion': Field.choice(['normal', 'calm']),
        'units': Field.choice(['kg', 'lb']),
        'length_units': Field.choice(['cm', 'in']),
        'language': Field.choice([
          'ar', 'bn', 'de', 'en', 'es', 'fa', 'fr', 'hi', 'id', 'it', 'ja', 'ko', 'nl', 'pl', 'pt', 'ru', 'tr', 'uk', //
          'ur', 'vi', 'zh', 'zh_Hant',
        ]),
        'week_start': Field.choice(['mon', 'sat', 'sun']),
        'day_start': Field.whole(0, 6, units: _h),
        'auto_advance': _onOff,
        'countdown': _onOff,
        'keep_awake': _onOff,
        'number_entry': Field.choice(['type', 'wheel']),
        'alarm': Field.choice(['loud', 'quiet', 'vibrate']),
        'ask_check_in': _onOff,
        'day_cards': Field.list(['focus', 'suggestions', 'week', 'routines']),
        'trackers_on': Field.list(foodTrackers),
        'trackers_off': Field.list(foodTrackers),
      },
      needs: {'': ['any']},
      touches: {
        'theme', 'dark', 'textSize', 'calm', 'units', 'lengthUnits', 'language', 'weekStart', 'dayCutoff', 'autoAdvance', //
        'countdown', 'keepAwake', 'typeNum', 'alarmStyle', 'checkIn', 'showFocus', 'showRecs', 'showWeek', 'showRoutineRow',
        'nutrition',
      }),
  ActionRow('start_job', Topic.settings, 'a big AI job that costs money; brief = what was agreed. body needs a yes for its photos',
      mode: Mode.ask,
      owner: Owner.both,
      fields: {
        'kind': Field.choice(['week', 'menu', 'block', 'body', 'report', 'quit_plan']),
        'from': _date,
        'weeks': Field.whole(2, 16),
        'brief': Field.text(1500),
      },
      needs: {'': ['kind']},
      touches: {..._dated, ..._week, 'custom', 'nutrition'},
      watch: {Watch.week}),

  // ---------- people ----------
  ActionRow('set_challenge', Topic.people, 'challenges with friends',
      mode: Mode.ask,
      owner: Owner.server,
      ref: true,
      choose: 'do',
      fields: {
        'do': Field.choice(['join', 'leave', 'create']),
        'kind': Field.choice(['workouts', 'checkins', 'water', 'steps', 'smokefree', 'protein', 'nosugar', 'sleep']),
        'target': Field.number(0, 100000),
        'days': Field.whole(3, 120),
        'title': _name,
        'from': _date,
      },
      needs: {'': ['do'], 'join': ['ref'], 'leave': ['ref'], 'create': ['kind', 'days']}),
  ActionRow('set_sharing', Topic.people, 'what friends may see',
      mode: Mode.ask,
      owner: Owner.server,
      fields: {'board': _onOff, 'body_fat': _onOff, 'weight_change': _onOff, 'partner': Field.text(60, clear: false), 'partner_on': _onOff},
      needs: {'': ['board|body_fat|weight_change|partner_on']}),
];

const _refsOrRest = Field(FieldType.refs, most: 2, values: ['rest']);

/// The food page's parts that may be switched.
const foodTrackers = [
  'calories', 'protein', 'carbs', 'fat', 'fiber', 'animal', 'quality', 'fats', 'sugarSodium', 'minerals', 'water', //
  'shake', 'supplements', 'weight', 'week', 'prep', 'foods', 'plans',
];

final Map<String, ActionRow> actionCatalog = {for (final r in actionRows) r.op: r};

const _measures = ['neck', 'shoulders', 'chest', 'arm', 'forearm', 'waist', 'abdomen', 'hips', 'thigh', 'calf'];

/// Keys and limits of `log_entry` values, by kind. A kind without key uses ``.
const logValues = <String, Map<String, Field>>{
  'water': {'': Field.whole(1, 5000, units: _ml)},
  'weight': {'': Field.number(30, 250, units: _kg)},
  'pressure': {'': Field.whole(60, 260)},
  'supplement': {'': Field.number(0.25, 20)},
  'circuit': {'': Field.whole(1, 300, units: _min)},
  'cigarette': {'': Field.whole(1, 60)},
  'craving': {'': Field.whole(1, 10)},
  'measure': {
    'neck': _length, 'shoulders': _length, 'chest': _length, 'arm': _length, 'forearm': _length, 'waist': _length, //
    'abdomen': _length, 'hips': _length, 'thigh': _length, 'calf': _length,
    'bodyfat': Field.number(2, 70, units: ['%']),
    // Measures the person made: id c...
    'c*': Field.number(0, 100000),
  },
  'recovery': {'sauna': _minutes, 'cold': _minutes, 'contrast': _minutes, 'breath': _minutes},
  'checkin': {
    'weight': Field.number(30, 250, units: _kg),
    'sleep_hours': Field.number(0, 24, units: _h),
    'sleep_quality': Field.whole(1, 5),
    'energy': _ten,
    'stress': _ten,
    'soreness': _ten,
    'rhr': Field.whole(25, 140, units: ['bpm']),
    'hrv': Field.whole(5, 300, units: ['ms']),
    'steps': Field.whole(0, 100000),
    'note': Field.number(0, 0),
    'pain_*': Field.whole(0, 10),
  },
  'habit': {'caffeine': _times, 'alcohol': _times, 'sugar': _times, 'fastfood': _times},
  'test': {
    'e1rm_squat': Field.number(1, 600, units: _kg),
    'e1rm_bench': Field.number(1, 500, units: _kg),
    'e1rm_deadlift': Field.number(1, 600, units: _kg),
    'pullups': Field.whole(0, 200),
    'pushups': Field.whole(0, 500),
    'plank': Field.whole(1, 7200, units: _sec),
    'cooper': Field.whole(200, 6000, units: ['m', 'متر']),
    'rhr': Field.whole(25, 140, units: ['bpm']),
    'hr_recovery': Field.whole(0, 120, units: ['bpm']),
    'sit_reach': Field.number(-50, 60, units: _cm),
    'waist': _length,
  },
};

const _length = Field.number(5, 300, units: _cm);
const _minutes = Field.whole(1, 240, units: _min);
const _ten = Field.whole(1, 10);
const _times = Field.whole(1, 50);

/// The limits for one logged value; null when kind and key do not belong together.
Field? logValue(String kind, String key) {
  final keys = logValues[kind];
  if (keys == null) return null;
  if (key.contains('*')) return null;
  if (keys[key] case final f?) return f;
  if (kind == 'measure' && !_measures.contains(key) && RegExp(r'^c[a-zA-Z0-9_-]+$').hasMatch(key)) return keys['c*'];
  if (kind == 'checkin' && injuryAreas.containsKey(key.replaceFirst('pain_', '').replaceFirst(RegExp(r'_[lr]$'), '')) && key.startsWith('pain_')) return keys['pain_*'];
  return null;
}

// ---------- checking ----------

/// Why an action was refused.
enum Fault {
  notAnObject,
  unknownOperation,
  notForModel,
  unknownKey,
  twice,
  notAllowed,
  missing,
  notANumber,
  notWhole,
  wrongUnit,
  outOfRange,
  notAChoice,
  badDate,
  dateOutOfRange,
  badTime,
  badText,
  tooLong,
  badSets,
  badTempo,
  badReference,
  unknownReference,
  badGroup,
  tooMany,
  contradiction,
}

class ActionProblem {
  const ActionProblem(this.fault, this.where, [this.detail = '']);

  final Fault fault;

  /// The part of the action, such as `f.weight` or `items[2].sets`.
  final String where;
  final String detail;

  @override
  String toString() => '${fault.name} at $where${detail.isEmpty ? '' : ' ($detail)'}';
}

class ActionItem {
  const ActionItem({this.name = '', this.ref = '', this.amount, this.unit = '', this.kcal, this.protein, this.carbs, this.fat, this.sets = const [], this.rest, this.tempo = '', this.group = '', this.note = ''});

  final String name;
  final String ref;
  final num? amount;
  final String unit;
  final num? kcal;
  final num? protein;
  final num? carbs;
  final num? fat;
  final List<SetSpec> sets;
  final int? rest;
  final String tempo;
  final String group;
  final String note;

  Map<String, Object?> toJson() => {
        if (name.isNotEmpty) 'n': name,
        if (ref.isNotEmpty) 'ref': ref,
        'amt': ?amount,
        if (unit.isNotEmpty) 'unit': unit,
        'kcal': ?kcal,
        'p': ?protein,
        'c': ?carbs,
        'fat': ?fat,
        if (sets.isNotEmpty) 'sets': writeSets(sets),
        'rest': ?rest,
        if (tempo.isNotEmpty) 'tempo': tempo,
        if (group.isNotEmpty) 'grp': group,
        if (note.isNotEmpty) 'note': note,
      };
}

/// A checked action. Values in [fields] are typed: `num`, `bool`, `String`, `List<String>`, `List<num>`,
/// `List<SetSpec>`, or for plates and warm-up steps `List<(num, int)>`. An empty text means "remove it".
class CoachAction {
  const CoachAction(this.row, {this.ref = '', this.date = '', this.to = '', this.scope = '', this.fields = const {}, this.items = const [], this.said = '', this.why = ''});

  final ActionRow row;
  final String ref;
  final String date;
  final String to;
  final String scope;
  final Map<String, Object> fields;
  final List<ActionItem> items;
  final String said;
  final String why;

  String get op => row.op;

  T? field<T>(String key) => fields[key] is T ? fields[key] as T : null;

  Mode get mode => modeOf(this);

  Set<String> get dates => {
        if (date.isNotEmpty && to.isEmpty) date,
        if (date.isNotEmpty && to.isNotEmpty)
          for (var i = 0, n = daysBetween(date, to); i <= n; i++) addDays(date, i),
      };

  /// The wire form again, without what was not said. Checking it gives the same action.
  Map<String, Object?> toJson() => {
        'op': op,
        if (ref.isNotEmpty) 'ref': ref,
        if (date.isNotEmpty) 'date': date,
        if (to.isNotEmpty) 'to': to,
        if (scope.isNotEmpty) 'scope': scope,
        if (fields.isNotEmpty) 'f': [for (final e in fields.entries) {'k': e.key, 'v': _wire(e.value)}],
        if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
        if (said.isNotEmpty) 'said': said,
        if (why.isNotEmpty) 'why_fa': why,
      };

  static String _wire(Object v) => switch (v) {
        bool() => v ? 'yes' : 'no',
        num() => numText(v),
        List<SetSpec>() => writeSets(v),
        List<(num, int)>() => [for (final (a, b) in v) '${numText(a)}x$b'].join(','),
        // No session on a weekday.
        List(isEmpty: true) => 'rest',
        List() => [for (final x in v) x is num ? numText(x) : '$x'].join(','),
        _ => '$v',
      };
}

/// Whether this very action may run at once. Some values of an otherwise harmless operation need a yes, and
/// switching sharing off needs none.
Mode modeOf(CoachAction a) {
  switch (a.op) {
    case 'set_injury' when a.fields['do'] == 'close':
    // An own yes, because old late entries move to another day.
    case 'set_app_setting' when a.fields.containsKey('day_start'):
      return Mode.ask;
    // These change how what is already logged is counted.
    case 'edit_exercise'
        when a.ref.isNotEmpty &&
            const {'mode', 'sides', 'pair', 'assisted', 'bodyweight', 'body_share', 'reps_only'}.any(a.fields.containsKey):
      return Mode.ask;
    // Without its topic it is not known whether the fact is about health; food holds the allergies.
    case 'edit_memory' when const {'remove', 'change'}.contains(a.fields['do']):
      final topic = a.fields['topic'];
      return topic == null || const {'injury', 'health', 'food'}.contains(topic) ? Mode.ask : Mode.auto;
    case 'set_sharing':
      final on = const ['board', 'body_fat', 'weight_change', 'partner_on'].any((k) => a.fields[k] == true);
      return on ? Mode.ask : Mode.auto;
  }
  return a.row.mode;
}

class ActionCheck {
  const ActionCheck(this.action, this.problems);

  /// Null when anything is wrong with it. There is no half accepted action.
  final CoachAction? action;
  final List<ActionProblem> problems;

  bool get ok => action != null;
}

/// Whether a name of a record is known. [part] says where it stood: `ref`, `items`, or the name of the field.
typedef KnownRef = bool Function(String ref, String op, String part);

const _wireKeys = {'op', 'ref', 'date', 'to', 'scope', 'f', 'items', 'said', 'why_fa'};
final _refText = RegExp(r'^[^\s,\[\]{}"]{1,200}$');

/// The context writes aliases as [s1]; the model may leave the brackets on.
String _bare(String s) => s.length > 2 && s.startsWith('[') && s.endsWith(']') ? s.substring(1, s.length - 1) : s;

/// Checks one action as the model or the app wrote it. Empty text, an empty list, null, and 0 in an item mean "not
/// given"; a value in `f` is always given, also 0. [today] is the app's own day.
ActionCheck checkAction(Object? raw, {required String today, bool fromModel = true, KnownRef? known}) {
  if (raw is! Map) return const ActionCheck(null, [ActionProblem(Fault.notAnObject, '')]);
  final op = raw['op'];
  final row = op is String ? actionCatalog[op] : null;
  if (row == null) return ActionCheck(null, [ActionProblem(Fault.unknownOperation, 'op', '$op')]);
  if (fromModel && !row.forModel) return ActionCheck(null, [ActionProblem(Fault.notForModel, 'op', row.op)]);
  final c = _Checker(row, today, known);
  final action = c.run(raw);
  return ActionCheck(c.problems.isEmpty ? action : null, c.problems);
}

class _Checker {
  _Checker(this.row, this.today, this.known);

  final ActionRow row;
  final String today;
  final KnownRef? known;
  final problems = <ActionProblem>[];

  void bad(Fault f, String where, [String detail = '']) => problems.add(ActionProblem(f, where, detail));

  String text(Map raw, String key, {int most = 80}) {
    final v = raw[key];
    if (v == null) return '';
    if (v is! String) {
      bad(Fault.badText, key);
      return '';
    }
    final s = v.trim();
    if (s.length > most) bad(Fault.tooLong, key);
    return s;
  }

  CoachAction run(Map raw) {
    for (final k in raw.keys) {
      if (!_wireKeys.contains(k)) bad(Fault.unknownKey, '$k');
    }
    final ref = _bare(text(raw, 'ref', most: 200)), date = text(raw, 'date'), to = text(raw, 'to'), scope = text(raw, 'scope');
    final said = text(raw, 'said', most: 2000), why = text(raw, 'why_fa', most: 500);
    if (ref.isNotEmpty) row.ref ? reference(ref, 'ref') : bad(Fault.notAllowed, 'ref');
    if (date.isNotEmpty) row.date ? day(date, 'date') : bad(Fault.notAllowed, 'date');
    if (to.isNotEmpty) {
      if (!row.to) {
        bad(Fault.notAllowed, 'to');
      } else if (day(to, 'to') && parseDay(date) != null && to.compareTo(date) < 0) {
        bad(Fault.contradiction, 'to', 'before date');
      } else if (date.isEmpty) {
        bad(Fault.missing, 'date');
      }
    }
    if (scope.isNotEmpty) {
      if (!row.scope) {
        bad(Fault.notAllowed, 'scope');
      } else if (scope != 'date' && scope != 'always') {
        bad(Fault.notAChoice, 'scope', scope);
      }
    }
    final fields = values(raw['f']);
    final items = itemList(raw['items']);
    final a = CoachAction(row, ref: ref, date: date, to: to, scope: scope, fields: fields, items: items, said: said, why: why);
    needed(a);
    unused(a);
    rules(a);
    return a;
  }

  bool day(String s, String where) {
    if (parseDay(s) == null) {
      bad(Fault.badDate, where, s);
      return false;
    }
    final n = daysBetween(today, s);
    if (n < -row.pastDays || n > row.futureDays) {
      bad(Fault.dateOutOfRange, where, s);
      return false;
    }
    return true;
  }

  bool reference(String s, String part, [String? where]) {
    if (!_refText.hasMatch(s)) {
      bad(Fault.badReference, where ?? part, s);
      return false;
    }
    if (known != null && !known!(s, row.op, part)) {
      bad(Fault.unknownReference, where ?? part, s);
      return false;
    }
    return true;
  }

  Map<String, Object> values(Object? raw) {
    final out = <String, Object>{};
    if (raw == null) return out;
    if (raw is! List) {
      bad(Fault.badText, 'f');
      return out;
    }
    for (final e in raw) {
      if (e is! Map) {
        bad(Fault.notAnObject, 'f');
        continue;
      }
      for (final k in e.keys) {
        if (k != 'k' && k != 'v') bad(Fault.unknownKey, 'f.$k');
      }
      final key = e['k'];
      if (key is! String) {
        bad(Fault.badText, 'f.k');
        continue;
      }
      // Strict schemas make the model fill empty rows.
      if (key.isEmpty && (e['v'] == null || e['v'] == '')) continue;
      final field = fieldOf(key);
      if (field == null) {
        bad(Fault.unknownKey, 'f.$key');
        continue;
      }
      if (out.containsKey(key)) {
        bad(Fault.twice, 'f.$key');
        continue;
      }
      final v = row.op == 'log_entry' && key == 'value' ? loggedValue(e['v']) : value(field, e['v'], key);
      if (v != null) out[key] = v;
    }
    return out;
  }

  /// The unit and limits depend on the kind, which may stand later in the list; see [rules].
  Object? loggedValue(Object? raw) {
    final v = raw is String ? raw.trim() : (raw is num && raw.isFinite ? numText(raw) : null);
    final m = v == null ? null : RegExp(r'^[-−+]?\d+(?:\.\d+)?').firstMatch(latinDigits(v));
    if (m == null) {
      bad(v == '' ? Fault.missing : Fault.notANumber, 'f.value', '$raw');
      return null;
    }
    valueText = v;
    return num.parse(m[0]!.replaceAll('−', '-'));
  }

  Field? fieldOf(String key) {
    if (row.fields[key] case final f? when !key.contains('*')) return f;
    final colon = key.indexOf(':');
    if (colon < 0) return null;
    final head = key.substring(0, colon), tail = key.substring(colon + 1);
    final f = row.fields['$head:*'];
    if (f == null) return null;
    if (head == 'muscle_sets') return tail == 'all' || muscleIds.contains(tail) ? f : null;
    if (head == 'lift_goal') return reference(tail, key, 'f.$key') ? f : null;
    return RegExp(r'^[a-zA-Z0-9_\u0600-\u06FF \u200c-]{1,60}$').hasMatch(tail) ? f : null;
  }

  Object? value(Field f, Object? raw, String key) {
    final where = 'f.$key';
    final v = switch (raw) {
      String() => raw.trim(),
      bool() => raw ? 'yes' : 'no',
      num() when raw.isFinite => numText(raw),
      null => '',
      _ => null,
    };
    if (v == null) {
      bad(Fault.badText, where);
      return null;
    }
    if (v.isEmpty) {
      if (f.clear) return '';
      bad(Fault.missing, where);
      return null;
    }
    switch (f.type) {
      case FieldType.number || FieldType.whole:
        return number(f, v, where);
      case FieldType.choice:
        if (f.values.contains(v)) return v;
        bad(Fault.notAChoice, where, v);
        return null;
      case FieldType.onOff:
        if (const {'yes', 'on', 'true'}.contains(v)) return true;
        if (const {'no', 'off', 'false'}.contains(v)) return false;
        bad(Fault.notAChoice, where, v);
        return null;
      case FieldType.date:
        if (parseDay(v) != null) return v;
        bad(Fault.badDate, where, v);
        return null;
      case FieldType.time:
        final m = minuteOf(v);
        if (m != null) return '${'${m ~/ 60}'.padLeft(2, '0')}:${'${m % 60}'.padLeft(2, '0')}';
        bad(Fault.badTime, where, v);
        return null;
      case FieldType.text:
        if (v.length <= (f.most ?? 500)) return v;
        bad(Fault.tooLong, where);
        return null;
      case FieldType.tempo:
        if (isTempo(v)) return latinDigits(v);
        bad(Fault.badTempo, where, v);
        return null;
      case FieldType.sets:
        return sets(v, where);
      case FieldType.ref:
        return reference(_bare(v), key, where) ? _bare(v) : null;
      case FieldType.refs:
        if (f.values.contains(v)) return <String>[];
        return parts(f, v, where, (x) => reference(_bare(x), key, where) ? _bare(x) : null);
      case FieldType.list:
        if (f.values.isNotEmpty) {
          return parts(f, v, where, (x) {
            if (f.values.contains(x)) return x;
            bad(Fault.notAChoice, where, x);
            return null;
          });
        }
        return parts<num>(f, v, where, (x) => number(f, x, where));
      case FieldType.plates || FieldType.ramp:
        final ramp = f.type == FieldType.ramp;
        final out = <(num, int)>[];
        for (final p in latinDigits(v).split(',')) {
          final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*%?\s*[x×]\s*(\d{1,2})\s*$').firstMatch(p);
          if (m == null) {
            bad(Fault.badText, where, p);
            return null;
          }
          final a = num.parse(m[1]!), b = int.parse(m[2]!);
          if (ramp ? a < 20 || a > 95 || b < 1 || b > 20 || wholeOf(a) == null : a <= 0 || a > 100 || b < 1 || b > 50) {
            bad(Fault.outOfRange, where, p);
            return null;
          }
          out.add((a, b));
        }
        if (out.length > (ramp ? 6 : 20) || {for (final (a, _) in out) a}.length != out.length) {
          bad(Fault.tooMany, where);
          return null;
        }
        return out;
    }
  }

  List<T>? parts<T extends Object>(Field f, String v, String where, T? Function(String) read) {
    final out = <T>[];
    for (final p in v.split(RegExp('[,،]'))) {
      final x = read(p.trim());
      if (x == null) return null;
      if (out.contains(x)) {
        bad(Fault.twice, where, p.trim());
        return null;
      }
      out.add(x);
    }
    if (out.length > (f.most ?? 20)) {
      bad(Fault.tooMany, where);
      return null;
    }
    return out;
  }

  num? number(Field f, String v, String where) {
    final m = RegExp(r'^([-−+]?\d+(?:\.\d+)?)\s*([^\s\d.,،].*)?$').firstMatch(latinDigits(v));
    if (m == null) {
      bad(Fault.notANumber, where, v);
      return null;
    }
    final unit = (m[2] ?? '').replaceAll('\u200c', ' ').trim();
    if (unit.isNotEmpty && !f.units.contains(unit.toLowerCase())) {
      bad(Fault.wrongUnit, where, unit);
      return null;
    }
    final n = num.parse(m[1]!.replaceAll('−', '-'));
    if (f.type == FieldType.whole && wholeOf(n) == null) {
      bad(Fault.notWhole, where, v);
      return null;
    }
    if (f.orZero && n == 0) return 0;
    if (!n.isFinite || (f.min != null && n < f.min!) || (f.max != null && n > f.max!)) {
      bad(Fault.outOfRange, where, v);
      return null;
    }
    if (f.values.isNotEmpty && !f.values.contains(numText(n))) {
      bad(Fault.notAChoice, where, v);
      return null;
    }
    return f.type == FieldType.whole ? wholeOf(n) : n;
  }

  /// Planned or logged sets. A planned set of zero repetitions is a mistake.
  List<SetSpec>? sets(String v, String where) {
    try {
      final out = parseSets(v);
      if (out.any((s) => s.reps == 0 && (s.rightReps ?? 0) == 0)) {
        bad(Fault.badSets, where, 'zero repetitions');
        return null;
      }
      return out;
    } on SetTextError catch (e) {
      bad(Fault.badSets, where, e.part);
      return null;
    }
  }

  List<ActionItem> itemList(Object? raw) {
    if (raw == null) return const [];
    if (raw is! List) {
      bad(Fault.badText, 'items');
      return const [];
    }
    if (raw.isEmpty) return const [];
    if (row.items == Items.none) {
      bad(Fault.notAllowed, 'items');
      return const [];
    }
    if (raw.length > row.maxItems) bad(Fault.tooMany, 'items');
    final out = [for (var i = 0; i < raw.length; i++) ?item(raw[i], 'items[$i]')];
    groups(out);
    if (row.items == Items.refs && {for (final i in out) i.ref}.length != out.length) bad(Fault.twice, 'items');
    return out;
  }

  static const _allItemKeys = {'n', 'ref', 'amt', 'unit', 'kcal', 'p', 'c', 'fat', 'sets', 'rest', 'tempo', 'grp', 'note'};

  ActionItem? item(Object? raw, String at) {
    if (raw is! Map) {
      bad(Fault.notAnObject, at);
      return null;
    }
    final allowed = itemKeys[row.items]!;
    final given = <String, Object>{};
    for (final e in raw.entries) {
      final k = '${e.key}', v = e.value;
      if (!_allItemKeys.contains(k)) {
        bad(Fault.unknownKey, '$at.$k');
      } else if (v == null || v == '' || v == 0) {
        continue;
      } else if (!allowed.contains(k)) {
        bad(Fault.notAllowed, '$at.$k');
      } else {
        given[k] = v as Object;
      }
    }
    String word(String k, int most) {
      final v = given[k];
      if (v == null) return '';
      if (v is! String) {
        bad(Fault.badText, '$at.$k');
        return '';
      }
      if (v.trim().length > most) bad(Fault.tooLong, '$at.$k');
      return v.trim();
    }

    num? amount(String k, num lo, num hi, {bool whole = false}) {
      final v = given[k];
      if (v == null) return null;
      if (v is! num || !v.isFinite) {
        bad(Fault.notANumber, '$at.$k', '$v');
        return null;
      }
      if (whole && wholeOf(v) == null) {
        bad(Fault.notWhole, '$at.$k', '$v');
        return null;
      }
      if (v < lo || v > hi) {
        bad(Fault.outOfRange, '$at.$k', numText(v));
        return null;
      }
      return whole ? wholeOf(v) : v;
    }

    final ref = _bare(word('ref', 200)), name = word('n', 100);
    if (ref.isNotEmpty) reference(ref, 'items', '$at.ref');
    if (ref.isEmpty && name.isEmpty) bad(Fault.missing, '$at.${row.items == Items.refs ? 'ref' : 'n'}');
    final steps = row.items == Items.steps, foods = row.items == Items.foods;
    final unit = word('unit', 20).toLowerCase();
    if (unit.isNotEmpty) {
      final units = steps ? _sec : foodUnits;
      if (!units.contains(unit)) bad(Fault.wrongUnit, '$at.unit', unit);
    }
    final amt = amount('amt', steps ? 5 : 0.01, steps ? 3600 : 10000, whole: steps);
    if (steps && amt == null && !given.containsKey('amt')) bad(Fault.missing, '$at.amt');
    if (foods && given.containsKey('amt') && unit.isEmpty) bad(Fault.missing, '$at.unit');
    if (foods && unit.isNotEmpty && !given.containsKey('amt')) bad(Fault.missing, '$at.amt');
    final setText = word('sets', 1000), tempo = word('tempo', 20), group = word('grp', foods ? 30 : 1);
    if (tempo.isNotEmpty && !isTempo(tempo)) bad(Fault.badTempo, '$at.tempo', tempo);
    if (!foods && group.isNotEmpty && !RegExp(r'^[a-zA-Z]$').hasMatch(group)) bad(Fault.badGroup, '$at.grp', group);
    return ActionItem(
      name: name,
      ref: ref,
      amount: amt,
      unit: unit,
      kcal: amount('kcal', 0, 10000),
      protein: amount('p', 0, 1000),
      carbs: amount('c', 0, 1000),
      fat: amount('fat', 0, 1000),
      sets: setText.isEmpty ? const [] : sets(setText, '$at.sets') ?? const [],
      rest: amount('rest', steps ? 1 : 15, steps ? 3600 : 600, whole: true)?.toInt(),
      tempo: latinDigits(tempo),
      group: foods ? group : group.toLowerCase(),
      note: word('note', 500),
    );
  }

  /// A letter marks neighbours. Alone or torn apart it means nothing, and nothing is guessed.
  void groups(List<ActionItem> items) {
    if (row.items != Items.exercises) return;
    final seen = <String>{};
    for (var i = 0; i < items.length; i++) {
      final g = items[i].group;
      if (g.isEmpty || (i > 0 && items[i - 1].group == g)) continue;
      if (!seen.add(g)) bad(Fault.badGroup, 'items[$i].grp', 'torn apart');
      if (i + 1 >= items.length || items[i + 1].group != g) bad(Fault.badGroup, 'items[$i].grp', 'alone');
    }
  }

  bool has(CoachAction a, String need) => switch (need) {
        'ref' => a.ref.isNotEmpty,
        'date' => a.date.isNotEmpty,
        'scope' => a.scope.isNotEmpty,
        'items' => a.items.isNotEmpty,
        'items2' => a.items.length > 1,
        'any' => a.fields.keys.any((k) => k != row.choose),
        _ => a.fields.containsKey(need),
      };

  void needed(CoachAction a) {
    final chosen = row.choose.isEmpty ? null : a.fields[row.choose];
    for (final n in [...?row.needs[''], if (chosen is String) ...?row.needs[chosen]]) {
      if (n.split('|').any((x) => has(a, x))) continue;
      // Already told why it was not accepted.
      if (problems.any((p) => n.split('|').any((x) => p.where == x || p.where == 'f.$x' || (x == 'any' && p.where.startsWith('f.'))))) {
        continue;
      }
      bad(Fault.missing, n);
    }
  }

  static const _takesAll = {'create', 'start', 'open'};

  /// Nothing may be given that would be ignored.
  void unused(CoachAction a) {
    final chosen = row.choose.isEmpty ? null : a.fields[row.choose];
    if (chosen is! String) return;
    if (const {'create', 'open'}.contains(chosen) && a.ref.isNotEmpty) bad(Fault.contradiction, 'ref', 'something new has none');
    final needs = row.needs[chosen];
    if (needs == null || _takesAll.contains(chosen)) return;
    final named = {
      row.choose,
      for (final n in [...needs, ...?row.needs[''], ...?row.also[''], ...?row.also[chosen]]) ...n.split('|'),
    };
    if (a.items.isNotEmpty && !named.contains('items') && !named.contains('items2')) bad(Fault.notAllowed, 'items', chosen);
    if (named.contains('any')) return;
    for (final k in a.fields.keys) {
      if (!named.contains(k)) bad(Fault.notAllowed, 'f.$k', chosen);
    }
  }

  void rules(CoachAction a) {
    final f = a.fields;
    void clash(String where, String why) => bad(Fault.contradiction, where, why);
    switch (a.op) {
      case 'set_plan_day':
        final given = [a.items.isNotEmpty, f['rest'] == true, f['reset'] == true].where((x) => x).length;
        if (given > 1) clash('items', 'sessions, rest and reset exclude each other');
        if (given == 0 && problems.isEmpty) bad(Fault.missing, 'items|rest|reset');
      case 'set_session':
        for (final (n, i) in a.items.indexed) {
          if (i.sets.isEmpty && !problems.any((p) => p.where == 'items[$n].sets')) bad(Fault.missing, 'items[$n].sets');
        }
      case 'edit_session_exercise':
        if (a.scope == 'date' && a.date.isEmpty) bad(Fault.missing, 'date');
        if (f['do'] == 'replace' && a.items.length > 1) bad(Fault.tooMany, 'items');
        if (f['do'] == 'alternative' && a.items.length > 3) bad(Fault.tooMany, 'items');
      case 'log_entry':
        final kind = f['kind'], key = f['key'] as String? ?? '', v = f['value'];
        if (kind is! String || kind == 'food') {
          return;
        }
        final limits = logValue(kind, key);
        if (limits == null) {
          bad(key.isEmpty ? Fault.missing : Fault.notAChoice, 'f.key', key);
        } else if (kind == 'measure' && !logValues['measure']!.containsKey(key) && !reference(key, 'key', 'f.key')) {
          // An own measure of the person that does not exist, or a typing mistake.
          return;
        } else if (v == null && key != 'note' && kind == 'checkin' && problems.isEmpty) {
          bad(Fault.missing, 'f.value');
        } else if (v != null && key != 'note') {
          number(limits, valueText!, 'f.value');
        }
        if (key == 'note' && v != null) bad(Fault.notAllowed, 'f.value');
        if (kind == 'pressure') ordered(f, 'low', 'value');
      case 'fix_entry':
        ordered(f, 'low', 'value');
        ordered(f, 'hr_avg', 'hr_max', same: true);
      case 'log_past_workout':
        if (f['how'] == 'as_planned' && a.items.isNotEmpty) clash('items', 'as planned and changed');
      case 'set_targets':
        if (f['automatic'] == true && f.keys.any((k) => const {'kcal', 'protein', 'carbs', 'fat'}.contains(k))) {
          clash('f.automatic', 'automatic and own numbers');
        }
        if (f.containsKey('lift_goal_date') && !f.keys.any((k) => k.startsWith('lift_goal:'))) bad(Fault.missing, 'lift_goal:*');
        if (f['lift_goal_date'] case final String d when d.compareTo(today) < 0) bad(Fault.dateOutOfRange, 'f.lift_goal_date', d);
      case 'set_training_rules':
        final lo = f['low'], hi = f['high'];
        if (lo is num && hi is num && hi <= lo) clash('f.high', 'not above low');
        final n = f['work_sets'], most = f['max_sets'];
        if (n is num && most is num && most <= n) clash('f.max_sets', 'not above work_sets');
        if (a.ref.isEmpty) {
          for (final k in const ['progress', 'step', 'low', 'high', 'work_sets', 'max_sets', 'fails', 'deload_percent', 'max_rpe', 'scheme', 'drop_percent', 'training_max', 'warmup', 'hold_step', 'rep_hold']) {
            if (f.containsKey(k)) {
              bad(Fault.missing, 'ref', k);
              break;
            }
          }
        }
      case 'set_injury':
        if (f['since'] case final String d when d.compareTo(today) > 0) bad(Fault.dateOutOfRange, 'f.since', d);
      case 'set_profile':
        if (f['birth'] case final String d) {
          final years = daysBetween(d, today) / 365.25;
          if (years < 10 || years > 100) bad(Fault.dateOutOfRange, 'f.birth', d);
        }
      case 'set_sharing':
        if (f.containsKey('partner') != f.containsKey('partner_on')) bad(Fault.missing, f.containsKey('partner') ? 'f.partner_on' : 'f.partner');
      case 'set_app_setting':
        final on = f['trackers_on'], off = f['trackers_off'];
        if (on is List && off is List && on.any(off.contains)) clash('f.trackers_off', 'on and off');
      case 'edit_food_library':
        if (f['do'] == 'create' && f['kind'] != 'food' && a.items.isEmpty) bad(Fault.missing, 'items');
      case 'edit_health':
        if (f['kind'] == 'blood_value' && f['do'] == 'add' && !f.containsKey('value')) bad(Fault.missing, 'f.value');
      case 'edit_live_workout':
        if (f['do'] == 'replace' && a.items.length > 1) bad(Fault.tooMany, 'items');
    }
  }

  /// The first of two numbers must be the smaller one.
  void ordered(Map<String, Object> f, String low, String high, {bool same = false}) {
    final a = f[low], b = f[high];
    if (a is num && b is num && (a > b || (a == b && !same))) bad(Fault.contradiction, 'f.$low', 'not below $high');
  }

  String? valueText;
}

/// Units of a food amount.
const foodUnits = [
  'g', 'گرم', 'kg', 'ml', 'l', 'serving', 'piece', 'slice', 'cup', 'glass', 'tbsp', 'tsp', 'scoop', 'handful', 'plate', //
  'bowl', 'skewer', 'عدد', 'لیوان', 'قاشق', 'کفگیر', 'بشقاب', 'کاسه', 'سیخ', 'برش', 'کف دست', 'پرس',
];

const maxActions = 12, maxOptions = 3;

typedef GroupCheck = ({List<CoachAction> actions, List<ActionProblem> problems});

/// Checks a group that is applied as one step. One wrong action refuses all of them.
GroupCheck checkGroup(Object? raw, {required String today, bool fromModel = true, KnownRef? known}) {
  if (raw is! List || raw.isEmpty) return (actions: const [], problems: const [ActionProblem(Fault.missing, 'changes')]);
  final problems = <ActionProblem>[], actions = <CoachAction>[];
  if (raw.length > maxActions) problems.add(const ActionProblem(Fault.tooMany, 'changes'));
  for (final (i, x) in raw.indexed) {
    final c = checkAction(x, today: today, fromModel: fromModel, known: known);
    if (c.action case final a?) actions.add(a);
    for (final p in c.problems) {
      problems.add(ActionProblem(p.fault, 'changes[$i]${p.where.isEmpty ? '' : '.${p.where}'}', p.detail));
    }
  }
  // Two wishes for the same day in one step would depend on their order.
  final days = <String>{}, status = <String>{}, slots = <String>{};
  for (final (i, a) in actions.indexed) {
    final free = switch (a.op) {
      'set_plan_day' => days.add(a.date),
      'set_session' => slots.add('${a.date} ${a.fields['slot'] ?? 'single'}'),
      'set_day_status' => a.dates.map(status.add).toList().every((x) => x),
      _ => true,
    };
    if (!free) problems.add(ActionProblem(Fault.twice, 'changes[$i].date', a.date));
  }
  for (final (i, a) in actions.indexed) {
    // A new session is pinned to its date by itself; rest or the normal week would throw it away again.
    final off = a.op == 'set_plan_day' && a.items.isEmpty;
    if (off && slots.any((s) => s.startsWith(a.date))) problems.add(ActionProblem(Fault.contradiction, 'changes[$i].date', a.date));
  }
  return (actions: problems.isEmpty ? actions : const [], problems: problems);
}

/// The top-level keys a group can change, for copying and putting back.
Set<String> touchedKeys(Iterable<CoachAction> actions) => {for (final a in actions) ...a.row.touches};

// ---------- for the model ----------

Map<String, Object?> _obj(Map<String, Object?> props) =>
    {'type': 'object', 'properties': props, 'required': props.keys.toList(), 'additionalProperties': false};

const _s = {'type': 'string'}, _n = {'type': 'number'};

/// The JSON schema of one ACTION. Every field is required, as strict schemas want it; empty means not given. Only
/// the operations of [topics] may be named.
Map<String, Object?> actionSchema({Set<Topic> topics = const {Topic.core}}) => _obj({
      'op': {
        'type': 'string',
        'enum': [for (final r in actionRows) if (r.forModel && topics.contains(r.topic)) r.op],
      },
      'ref': _s,
      'date': _s,
      'to': _s,
      'scope': {
        'type': 'string',
        'enum': ['', 'date', 'always'],
      },
      'f': {
        'type': 'array',
        'items': _obj({'k': _s, 'v': _s}),
      },
      'items': {
        'type': 'array',
        'items': _obj({
          'n': _s, 'ref': _s, 'amt': _n, 'unit': _s, 'kcal': _n, 'p': _n, 'c': _n, 'fat': _n, //
          'sets': _s, 'rest': _n, 'tempo': _s, 'grp': _s, 'note': _s,
        }),
      },
      'said': _s,
      'why_fa': _s,
    });

const _common = '''
ACTION {op,ref,date,to,scope,f:[{k,v}],items,said,why_fa}. Unused parts empty. State the wanted end, never a difference. key?=yes|no.
date=YYYY-MM-DD. ref=an alias from the context. said=exact words of the message. why_fa=one short reason with the person's numbers.
Exercise item: n or ref, sets, rest (s), tempo 3-1-1-0, grp (same letter on neighbours=superset), note. Food item: n, amt, unit, kcal, p, c, fat.
sets "w:10x40 | 8-10x80@8 | d:10x60": w warm-up, d drop, f failure, rp rest-pause, c cluster; xKg @RPE; 45s; 5km; /side.
''';

/// The text that explains one topic to the model, short because it is paid for in every call.
String describeActions(Topic topic) {
  final out = StringBuffer(topic == Topic.core ? _common : '');
  for (final r in actionRows) {
    if (r.topic != topic || !r.forModel) continue;
    out.writeln('${r.op}: ${r.about}');
    final head = [if (r.ref) 'ref', if (r.date) 'date', if (r.to) 'to', if (r.scope) 'scope', if (r.items != Items.none) 'items'];
    out.writeln(' ${[
      ...head,
      for (final e in r.fields.entries) _shape(e.key, e.value),
    ].join(' ')}');
    if (r.op == 'log_entry') out.writeln(' keys ${_logKeys(tests: false)}, test: see topic body');
  }
  if (topic == Topic.body) out.writeln('log_entry keys ${_logKeys(tests: true)}');
  if (topic == Topic.core) {
    final more = <String>[
      for (final t in Topic.values)
        if (t != Topic.core) '${t.name}(${[for (final r in actionRows) if (r.topic == t) r.op].join(' ')})',
    ];
    out.writeln('More by lookup what=actions q=topic: ${more.join(' ')}');
  }
  return out.toString();
}

String _logKeys({required bool tests}) => [
      for (final e in logValues.entries)
        if (!e.value.containsKey('') && (e.key == 'test') == tests) '${e.key}:${[for (final k in e.value.keys) if (k != 'c*') k.replaceAll('*', 'AREA')].join('|')}',
    ].join(' ');

/// Limits are only told where the model could not guess them: scales and fixed choices. The rest is checked anyway.
String _shape(String key, Field f) {
  final scale = f.max != null && f.max! <= 10 && f.units.isEmpty;
  final unit = f.units.isEmpty || f.units.first == key ? '' : '(${f.units.first})';
  return switch (f.type) {
    FieldType.choice => '$key=${f.values.join('|')}',
    FieldType.number || FieldType.whole => f.values.isNotEmpty
        ? '$key$unit=${f.values.join('|')}'
        : '$key$unit${scale ? '=${numText(f.min!)}..${numText(f.max!)}' : ''}',
    FieldType.onOff => '$key?',
    FieldType.date => '$key=date',
    FieldType.time => '$key=HH:MM',
    FieldType.list => f.values.isEmpty ? '$key=numbers,' : '$key=list of ${f.values.join('|')}',
    FieldType.plates => '$key=20x4,10x2',
    FieldType.ramp => '$key=50x8,70x5',
    FieldType.refs => '$key=refs,',
    _ => key,
  };
}

/// Rough number of tokens of a text: three ASCII signs or two others make one. On the careful side for lists of
/// short words; the real number comes with the answer of the provider.
int estimateTokens(String text) {
  var ascii = 0, other = 0;
  for (final c in text.runes) {
    c < 128 ? ascii++ : other++;
  }
  return (ascii / 3 + other / 2).ceil();
}
