import 'exercise_names.dart';
import 'move_loads.dart';

/// What the rules need to know about an exercise. Names are English: the app has no Persian exercise names yet.
class ExerciseRow {
  const ExerciseRow({
    required this.id,
    required this.name,
    required this.muscle,
    this.others = const [],
    this.equipment = 'Other',
    this.mode = '',
    this.needsWarmup = false,
    this.needsKit = false,
    this.stretch = false,
    this.loads = const {},
  });

  final String id;
  final String name;
  final String muscle;
  final List<String> others;
  final String equipment;

  /// Empty for sets and reps, otherwise `time` or `cardio`.
  final String mode;
  final bool needsWarmup;

  /// A bodyweight move that still needs a bar, a bench or the like.
  final bool needsKit;
  final bool stretch;

  /// What the move asks of the body, for the injury rules.
  final Set<String> loads;

  /// An exercise the person made, in the app's own JSON. When the name says nothing about the movement, everything
  /// usual for its muscle is assumed, so that an injury rather blocks too much than too little.
  factory ExerciseRow.custom(Map<Object?, Object?> j) {
    String text(String k) => j[k] is String ? j[k] as String : '';
    final muscle = text('p'), equipment = text('e'), mode = text('k');
    final byName = loadsOf(text('n')).toSet();
    return ExerciseRow(
      id: text('id'),
      name: text('n'),
      muscle: muscle,
      others: [for (final m in j['s'] is List ? j['s'] as List : const []) if (m is String) m],
      equipment: equipment.isEmpty ? 'Other' : equipment,
      mode: mode,
      stretch: j['ty'] == 'stretch',
      loads: j['ty'] == 'stretch'
          ? const {}
          : byName.isNotEmpty
              ? byName
              : {...?_usual[muscle], if (mode == 'cardio') 'impact'},
    );
  }
}

const _usual = {
  'chest': {'press', 'fly', 'dip'},
  'shoulders': {'overhead', 'raise'},
  'triceps': {'triceps', 'press', 'overhead'},
  'biceps': {'curl'},
  'forearm': {'grip', 'wristcurl'},
  'back': {'row', 'bentrow', 'pulldown', 'pullup'},
  'trapezius': {'neck', 'axial', 'grip'},
  'lowerback': {'spineext', 'hinge'},
  'abdomen': {'spineflex', 'antiext'},
  'obliques': {'twist'},
  'quads': {'squat', 'lunge', 'legpress', 'kneeext'},
  'hamstrings': {'hinge', 'kneeflex'},
  'glutes': {'thrust', 'hinge', 'lunge', 'abduct'},
  'calves': {'calf'},
};

/// Every exercise of the app's catalogue by id.
final Map<String, ExerciseRow> exerciseTable = {
  for (final row in exerciseRows)
    if (row.split('|') case [final id, final name, final muscle, final others, final equipment, final mode, final flags, final loads])
      id: ExerciseRow(
        id: id,
        name: name,
        muscle: muscle,
        others: others.isEmpty ? const [] : others.split(','),
        equipment: equipment,
        mode: mode,
        needsWarmup: flags.contains('w'),
        needsKit: flags.contains('k'),
        stretch: flags.contains('s'),
        loads: loads.isEmpty ? const {} : loads.split(',').toSet(),
      ),
};

const machineEquipment = {'Machine', 'Cable'};

/// Whether a move can be done away from a gym: no machine or cable, no barbell, nothing to hang from.
bool fitsTravel(ExerciseRow e) => !e.needsKit && const {'Bodyweight', 'Band', 'Dumbbell', 'Kettlebell'}.contains(e.equipment);
