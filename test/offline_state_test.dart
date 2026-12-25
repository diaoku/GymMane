import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/server/phone_stores.dart';
import 'package:gymmane/services/server/server_link.dart';
import 'package:gymmane/services/server/sync_engine.dart';
import 'package:gymmane/services/server/transport.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The real app state on top of the phone's copy.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? text;
  var rev = 0;
  var down = false;

  Future<Reply> send(String method, String path,
      {Uint8List? body, Map<String, String> headers = const {}, Duration? timeout}) async {
    if (down) return const Reply.failed();
    final h = {'content-type': 'application/json', 'x-gymmane-rev': '$rev'};
    if (path == 'api/rev') return Reply(200, utf8.encode('{"rev":$rev}'), h);
    if (method == 'GET') return text == null ? Reply(204, null, h) : Reply(200, utf8.encode(text!), h);
    if (rev != 0 && headers['x-gymmane-base-rev'] != '$rev') return Reply(409, utf8.encode('{"rev":$rev}'), h);
    text = utf8.decode(body!);
    return Reply(200, utf8.encode('{"rev":${++rev}}'), h);
  }

  late SyncEngine engine;
  var open = false;

  void closePage() {
    if (open) engine.dispose();
    open = false;
    ServerLink.instance.engine = null;
  }

  Future<void> openPage() async {
    closePage();
    final prefs = await SharedPreferences.getInstance();
    open = true;
    engine = SyncEngine(disk: PrefsStore(prefs), send: send, fromServer: true, backoff: const Duration(milliseconds: 5));
    ServerLink.instance
      ..onFlush = fit.persistNow
      ..onRemote = (text, {required conflict, required fromPhone}) {
        if (fit.isSessionActive || fit.isSessionComplete) return false;
        if (!fit.tryApplyBackup(Store.decodeState(text))) return false;
        fit.noteAdopted();
        return true;
      }
      ..engine = engine;
    await engine.open();
    await engine.connect();
    fit.loadFromStore();
    engine.deliver();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  Future<void> later([int ms = 60]) => Future<void>.delayed(Duration(milliseconds: ms));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.saveAndExit();
    fit.resetAllData();
    text = null;
    rev = 0;
    down = false;
  });

  tearDown(() {
    closePage();
    ServerLink.instance
      ..onRemote = null
      ..onFlush = null;
  });

  void logSet(int reps) {
    fit.startWorkout();
    fit.toggleMuscle('chest');
    fit.trainContinue();
    fit.startSession();
    fit.setSessionReps(0, 0, reps);
    fit.setSessionWeight(0, 0, 60);
    fit.toggleSet(0, 0);
    fit.persistNow();
  }

  test('loading and saving the real state again is no change', () async {
    await openPage();
    fit.addBodyweight(80);
    fit.addWater(250);
    fit.createRoutine('Push');
    fit.persistNow();
    await later();
    expect(engine.unsent, isFalse);
    final before = rev;
    await openPage();
    fit.persistNow();
    await later(500);
    expect(rev, before);
    expect(engine.unsent, isFalse);
  });

  test('fields of a newer app version stay when this version saves, a change from another device too', () async {
    await openPage();
    logSet(11);
    fit.finishSession();
    fit.saveAndExit();
    fit.addBodyweight(80);
    fit.persistNow();
    await later();
    final newer = jsonDecode(text!) as Map<String, dynamic>;
    newer['sessions'][0]['approx'] = true;
    newer['sessions'][0]['ex'][0]['s'][0]['side'] = 'left';
    newer['nutrition']['mood'] = 4;
    newer['profile']['coach'] = {'tone': 'calm'};
    newer['alarmSoundName'] = 'bell';
    newer['later'] = [1];
    text = jsonEncode(newer);
    rev++;
    await engine.check();
    await later(500);
    fit.addBodyweight(79);
    fit.persistNow();
    await later(500);
    final now = jsonDecode(text!) as Map<String, dynamic>;
    expect(now['bodyweight'], hasLength(2));
    expect(now['sessions'][0]['approx'], isTrue);
    expect(now['sessions'][0]['ex'][0]['s'][0]['side'], 'left');
    expect(now['nutrition']['mood'], 4);
    expect(now['profile']['coach'], {'tone': 'calm'});
    expect(now['alarmSoundName'], 'bell');
    expect(now['later'], [1]);

    fit.bodyweight.removeAt(0);
    fit.sessions.clear();
    fit.persistNow();
    await later(500);
    expect((jsonDecode(text!) as Map)['sessions'], isEmpty);
    expect((jsonDecode(text!) as Map)['bodyweight'], hasLength(1));
    final settled = rev;
    await openPage();
    fit.persistNow();
    await later(500);
    expect(rev, settled);
  });

  test('a set logged offline is there after a reload, with the workout still open, and reaches the server', () async {
    await openPage();
    fit.addBodyweight(80);
    fit.persistNow();
    await later();
    down = true;
    logSet(11);
    await later();
    expect(ServerLink.instance.offline, isTrue);
    expect(ServerLink.instance.unsent, isTrue);
    expect(ServerLink.instance.unsentChanges, greaterThan(0));

    // A reload: the workout is gone from memory and nothing more is saved.
    closePage();
    fit.saveAndExit();
    await openPage();
    expect(fit.session!.exercises.first.sets.first.reps, 11);
    expect(fit.session!.exercises.first.sets.first.done, isTrue);

    // Meanwhile another device adds something.
    final other = jsonDecode(text!) as Map<String, dynamic>;
    (other['bodyweight'] as List).add({'d': DateTime.now().toIso8601String(), 'kg': 79.0});
    text = jsonEncode(other);
    rev++;
    down = false;
    await engine.check();
    await later();
    expect(fit.session!.exercises.first.sets.first.reps, 11, reason: 'the open workout stays');
    expect((jsonDecode(text!) as Map)['live'], isNotNull);
    expect((jsonDecode(text!) as Map)['bodyweight'], hasLength(2));

    fit.finishSession();
    fit.saveAndExit();
    await later();
    await engine.check();
    await later();
    expect(fit.sessions.single.exercises.first.sets.first.reps, 11);
    expect(fit.bodyweight, hasLength(2));
    final now = jsonDecode(text!) as Map;
    expect(now['sessions'], hasLength(1));
    expect(now['bodyweight'], hasLength(2));
    expect(now.containsKey('live'), isFalse);
    // The app's own short save delay may still be running.
    await later(800);
    expect(engine.unsent, isFalse);
    final settled = rev;
    await engine.check();
    await later(500);
    expect(rev, settled);
  });
}
