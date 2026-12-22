/// What a move asks of the body, from its name: load, needed words, words that rule it out.
const _rules = <(String, String, String)>[
  ('squat', r'squat|get-up|wall sit|push press', r'thrust|single leg split|bulgarian|split'),
  ('deepknee', r'pistol|sissy|shrimp|skater squat|one leg squat|overhead squat|deep squat|cossack|hack squat|single-leg box', ''),
  ('lunge', r'lunge|split squat|step-up|step-down', ''),
  ('legpress', r'^leg press$|belt squat|hack squat', ''),
  ('kneeext', r'leg extension|sissy', ''),
  ('kneeflex', r'leg curl|hamstring curl|hamstring walkout|nordic', ''),
  ('hinge', r'deadlift|good morning|rack pull|pull through|swing|snatch|clean|high pull|windmill|hip airplane', r'pull-up'),
  ('bentrow', r'bent over row|pendlay|t-bar|meadows|rear delt row|bent-over', r'smith|cable rear delt row'),
  (
    'axial',
    r'barbell (full|front|bench front|bench|overhead|wide|one leg|hack|single leg split) squat|zercher|smith (full|single leg split) squat|good morning|barbell (standing|seated) .*(press|calf)|military|shoulder press|overhead press|push press|deadlift|rack pull|shrug|farmer|barbell (reverse )?lunge|barbell step|smith.*(calf|lunge|bulgarian)|clean|get-up',
    r'landmine|bodyweight',
  ),
  ('spineflex', r'crunch|sit-up|v-up|leg raise|knee raise|knee tuck|hollow|flutter|dragon|toe touch|heel touches|sprawl|l-sit hold|ring l-sit', r'side|calf|curl'),
  ('antiext', r'plank|roll|dead bug|bear|bird dog|inchworm|mountain climber|pallof', ''),
  ('twist', r'twist|woodchop|rotation|side bend|windmill|bicycle|cross-body crunch|heel touches|golf|tennis|padel|squash|badminton|side plank hip dip|landmine rotation|human flag', r'internal rotation'),
  ('spineext', r'back extension|superman|hyperextension|swim bench', ''),
  ('press', r'bench press|chest press|push-up|push up|floor press|close-grip bench|close grip press|wide-grip press|jm press|hammer press|tate|planche|reverse-grip bench', r'pike|handstand|scapular|wall push'),
  ('dip', r'\bdips?\b|muscle-up|support hold|l-sit|to skull', r'hip dip'),
  ('fly', r'fly|crossover|pec deck|pullover', r'reverse fly'),
  ('overhead', r'overhead (press|squat|tric)|shoulder press|military|arnold|push press|pike|handstand|wall walk|snatch|get-up|clean and press|halo|windmill|landmine press|back of the head|swimming|^tennis|badminton|volleyball|handball|skull press|seated overhead|upright|standing triceps extension|single arm dumbbell tricep', r'pull-apart'),
  ('pullup', r'pull-?up|pull up|chin-?up|hang$|muscle-up|lever$|back lever|front lever|human flag|hanging|climbing|skin the cat|hang\b', r'pull-up reach'),
  ('pulldown', r'pulldown|bent arm pullover|grip pullover|around pullover', ''),
  ('row', r'\brow\b|rowing|bench pull-ups', r'upright|bent over|pendlay|t-bar|meadows|rear delt'),
  ('raise', r'lateral raise|front raise|upright row|arm circles|y-raise|battle|shoulder band', r'rear'),
  ('rear', r'reverse fly|rear lateral|rear delt|face pull|pull-apart|\bt raise|snow angel|internal rotation|scapular', ''),
  ('curl', r'curl', r'leg curl|wrist|nordic|hamstring'),
  ('triceps', r'tricep|pushdown|skull|kickback|tate|jm press|extension \(on knee\)|crab', r'\bdips?\b|glute|banded kickback|back extension'),
  ('wristcurl', r'wrist curl|handgrip|reverse curl|zottman', ''),
  ('grip', r'deadlift|shrug|farmer|towel|climbing|pull-?up|chin-?up|hang\b|rack pull|swing|snatch|clean|rowing machine|battle|handgrip|golf|tennis|padel|squash|badminton', r'assisted|bodyweight|towel hamstring'),
  ('wristload', r'push-?up|push up|planche|handstand|frog stand|bear|crab|burpee|squat thrust|sprawl|mountain climber|plank (shoulder|jack)|wall walk|inchworm|dip|support hold|l-sit|front squat|clean|snatch|boxing', r'hip dip'),
  ('impact', r'jump|jack|\brun\b|\bhop\b|burpee|high knees|quick feet|lateral shuffle|sprawl|squat thrust|football|basketball|volleyball|tennis|padel|badminton|squash|handball|rugby|martial|skiing|dance|boxing|clap', r'table tennis|jackknife'),
  ('calf', r'calf raise|step-down', ''),
  ('adduct', r'adduction|sumo|cossack|lateral lunge|wide squat', ''),
  ('abduct', r'abduction|clamshell|fire hydrant|lateral walk|monster walk|side-lying leg|hip airplane', ''),
  ('thrust', r'thrust|glute bridge|frog pump|hip extension|donkey kick|glute kickback|banded kickback|pull through|stability ball ham', r'squat thrust'),
  ('climb', r'stair|climber|hiking|incline walk|step-up|elliptical|ski erg|surfing', r'mountain'),
  ('rowerg', r'rowing machine', ''),
  ('bike', r'bike|cycling', ''),
  ('walk', r'walk$', r'crab|wall|lateral|monster'),
  ('throw', r'handball|volleyball|tennis|badminton|padel|squash|boxing|martial|rugby|swimming|clap', ''),
  ('neck', r'shrug|upright row|high pull$|handstand|crunch|sit-up|halo|wall walk|turkish', ''),
];

/// The loads of a move by its English name. Empty when the name says nothing.
List<String> loadsOf(String name) {
  final n = name.toLowerCase();
  return [
    for (final (tag, yes, no) in _rules)
      if (RegExp(yes).hasMatch(n) && (no.isEmpty || !RegExp(no).hasMatch(n))) tag,
  ];
}

/// Muscle ids of the app.
const muscleIds = [
  'chest', 'shoulders', 'biceps', 'triceps', 'forearm', 'trapezius', 'back', 'lowerback', 'abdomen', 'obliques', //
  'quads', 'glutes', 'hamstrings', 'calves',
];
