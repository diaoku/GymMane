import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gymmane_server/gymmane_server.dart';

/// The server stopped at this moment.
class Killed implements Exception {}

/// Stops at the [at]th write of the journal, before it or after it. Everything later fails too, as it would.
class DyingStore extends CoachStore {
  DyingStore(super.dir, this.at, {required this.before});

  final int at;
  final bool before;
  int _writes = 0;
  bool _dead = false;

  @override
  Future<List<Object?>> updateList(String name, FutureOr<List<Object?>> Function(List<Object?> list) change,
      {Future<void> Function(List<Object?> list)? saved}) async {
    if (_dead) throw Killed();
    final last = name == 'ops' && ++_writes == at;
    if (last && before) {
      _dead = true;
      throw Killed();
    }
    final out = await super.updateList(name, change, saved: saved);
    if (last) {
      _dead = true;
      throw Killed();
    }
    return out;
  }
}

/// One person's coach on its own folder; [coach] makes another one there, as after a restart.
class Bench {
  Bench(this.dir, {this.cap = 1000000});

  final Directory dir;
  final double cap;
  late FakeProvider fake = FakeProvider((_) => answer());
  DateTime Function() clock = DateTime.now;

  static Future<Bench> make({Map<String, Object?> state = const {'sessions': []}}) async {
    final b = Bench(await Directory.systemTemp.createTemp('bench'));
    await File('${b.dir.path}/ai.json').writeAsString(jsonEncode({
      'review': false,
      'people': {
        AiAccess.solo: {'cap': b.cap, 'currency': 'IRT'},
      },
    }));
    final s = StateStore(b.dir.path);
    await s.open();
    await s.write(jsonEncode(state));
    return b;
  }

  static String answer([Map<String, Object?> more = const {}]) =>
      jsonEncode({'reply_fa': 'باشه', 'actions': [], 'red_flag': '', 'days': [], 'memory': {}, 'gyms': [], ...more});

  Future<Coach> coach({CoachStore? store}) async {
    final state = StateStore(dir.path), media = MediaFiles('${dir.path}/media');
    await state.open();
    await media.open();
    final c = Coach(
      store: store ?? CoachStore(dir.path),
      state: state,
      media: media,
      access: AiSeat(AiAccess(dir.path, const CoachKeys(jarvis: 'sk-secret-key')), AiAccess.solo),
      providerFor: (_, _) => fake,
      clock: () => clock(),
    );
    await c.open();
    return c;
  }

  Future<String> file(String doc) async {
    final f = File('${dir.path}/coach/$doc.json');
    return await f.exists() ? f.readAsString() : '';
  }
}

Map<String, Object?> action(String op, Map<String, String> fields, {String ref = '', String date = ''}) => {
      'op': op,
      if (ref.isNotEmpty) 'ref': ref,
      if (date.isNotEmpty) 'date': date,
      'f': [for (final e in fields.entries) {'k': e.key, 'v': e.value}],
    };
