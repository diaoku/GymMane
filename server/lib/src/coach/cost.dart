/// What a heavy AI job will probably cost, from the person's own earlier ones. There is no other source: without
/// history there is no number.
library;

/// Jobs the person can ask for, and the name of their main call in the usage list. A review and a correction follow
/// under the same name with `-review` and `-fix`.
const jobOps = {
  'week': 'week',
  'menu': 'meals',
  'block': 'block',
  'body': 'body',
  'report': 'report',
  'month': 'month',
  'quit_plan': 'quit',
};

const _most = 5;

/// `{amount, currency, jobs}`: the average of the last five finished jobs of [kind] paid in [currency], or null.
/// [unfinished] are the ids of jobs that failed or are still running.
Map<String, Object?>? estimateCost(List<Object?> usage, String kind, String currency, {Set<Object?> unfinished = const {}}) {
  final op = jobOps[kind], money = currency == 'IRT' ? 'toman' : 'usd';
  if (op == null) return null;
  final groups = <List<Map>>[], byJob = <Object, List<Map>>{};
  List<Map>? old;
  for (final u in usage) {
    if (u is! Map) continue;
    final main = u['op'] == op;
    if (!main && u['op'] != '$op-review' && u['op'] != '$op-fix') continue;
    final job = u['job'];
    if (job != null) {
      if (unfinished.contains(job)) continue;
      final known = byJob[job];
      known == null ? groups.add(byJob[job] = [u]) : known.add(u);
    } else if (main) {
      groups.add(old = [u]);
    } else if (old != null && !old.any((x) => x['op'] == u['op']) && _soon(old.last['at'], u['at'])) {
      // Written before calls had a job: the review and the correction came right after.
      old.add(u);
    }
  }
  final sums = <double>[];
  for (final g in groups.reversed) {
    // An estimated entry is a call that failed or did not say what it cost.
    if (!g.any((u) => u['op'] == op) || g.any((u) => u['est'] == true || u[money] is! num)) continue;
    final sum = g.fold(0.0, (a, u) => a + (u[money] as num));
    if (sum > 0) sums.add(sum);
    if (sums.length == _most) break;
  }
  if (sums.isEmpty) return null;
  final average = sums.reduce((a, b) => a + b) / sums.length;
  return {'amount': currency == 'IRT' ? average.ceil() : (average * 1000).ceil() / 1000, 'currency': currency, 'jobs': sums.length};
}

bool _soon(Object? a, Object? b) {
  final x = DateTime.tryParse('$a'), y = DateTime.tryParse('$b');
  return x != null && y != null && !y.isBefore(x) && y.difference(x) <= const Duration(minutes: 30);
}
