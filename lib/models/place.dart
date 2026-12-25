class GymPlace {
  const GymPlace({
    required this.id,
    required this.name,
    required this.equipment,
    this.plates = const {},
    this.bar,
    this.dumbbells = const [],
    this.kind = '',
    this.missing = const [],
    this.extra = const [],
    this.notes = '',
  });

  final String id;
  final String name;
  final Set<String> equipment;
  final Map<double, int> plates;
  final double? bar;
  final List<double> dumbbells;

  /// What the coach knows about the place: gym, home or travel, and gear in free text.
  final String kind;
  final List<String> missing;
  final List<String> extra;
  final String notes;

  GymPlace copyWith({
    String? name,
    Set<String>? equipment,
    Map<double, int>? plates,
    double? bar,
    bool clearBar = false,
    List<double>? dumbbells,
    String? kind,
    List<String>? missing,
    List<String>? extra,
    String? notes,
  }) =>
      GymPlace(
        id: id,
        name: name ?? this.name,
        equipment: equipment ?? this.equipment,
        plates: plates ?? this.plates,
        bar: clearBar ? null : (bar ?? this.bar),
        dumbbells: dumbbells ?? this.dumbbells,
        kind: kind ?? this.kind,
        missing: missing ?? this.missing,
        extra: extra ?? this.extra,
        notes: notes ?? this.notes,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'n': name,
        'e': equipment.toList(),
        if (plates.isNotEmpty) 'p': plates.map((k, v) => MapEntry(k.toString(), v)),
        if (bar != null) 'b': bar,
        if (dumbbells.isNotEmpty) 'db': dumbbells,
        if (kind.isNotEmpty) 'k': kind,
        if (missing.isNotEmpty) 'ms': missing,
        if (extra.isNotEmpty) 'xt': extra,
        if (notes.isNotEmpty) 'nt': notes,
      };

  factory GymPlace.fromJson(Map<String, dynamic> j) => GymPlace(
        id: (j['id'] ?? '') as String,
        name: (j['n'] ?? '') as String,
        equipment: ((j['e'] as List?) ?? const []).cast<String>().toSet(),
        plates: ((j['p'] as Map?) ?? const {})
            .map((k, v) => MapEntry(double.parse(k as String), (v as num).toInt())),
        bar: (j['b'] as num?)?.toDouble(),
        dumbbells: [for (final v in (j['db'] as List?) ?? const []) (v as num).toDouble()]..sort(),
        kind: j['k'] as String? ?? '',
        missing: [...((j['ms'] as List?) ?? const []).whereType<String>()],
        extra: [...((j['xt'] as List?) ?? const []).whereType<String>()],
        notes: j['nt'] as String? ?? '',
      );
}
