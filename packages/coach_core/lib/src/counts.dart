import 'set_text.dart';

/// Whether a set counts for volume (weekly sets, tonnage, adherence) and whether it counts for records (best set,
/// estimated 1RM, next weight, awards). The one answer for app, server and MCP.
typedef SetCounts = ({bool volume, bool records});

/// Answers for all sets of one exercise in their order, because a drop set is only a follow-up after a working set.
/// [approximate] marks sets confirmed from memory, [smallSession] a session like "only 10 minutes".
List<SetCounts> countSets(List<SetType> sets, {List<bool>? approximate, bool smallSession = false}) {
  final out = <SetCounts>[];
  var afterWork = false;
  for (var i = 0; i < sets.length; i++) {
    final type = sets[i];
    if (type == SetType.warmup) {
      out.add((volume: false, records: false));
      afterWork = false;
      continue;
    }
    final followUp = afterWork && const {SetType.drop, SetType.restPause, SetType.cluster}.contains(type);
    out.add((volume: true, records: !followUp && !smallSession && !(approximate?[i] ?? false)));
    afterWork = true;
  }
  return out;
}

/// The same for the sets of a logged exercise in the app's JSON: `k` is the kind, `ap` marks a set from memory and
/// `sm` a small session.
List<SetCounts> countLoggedSets(List<Object?> sets, {bool smallSession = false}) {
  final maps = [for (final s in sets) s is Map ? s : const <Object?, Object?>{}];
  return countSets(
    [for (final s in maps) SetType.values[(s['k'] is num ? (s['k'] as num).toInt() : 0).clamp(0, SetType.values.length - 1)]],
    approximate: [for (final s in maps) s['ap'] == true],
    smallSession: smallSession,
  );
}
