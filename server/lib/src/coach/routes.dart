import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../app_data.dart';
import 'coach.dart';
import 'cost.dart';
import 'llm.dart';

/// Handles `/api/coach/...` for one signed-in person. [route] is the part after `coach/`.
Future<void> handleCoach(HttpRequest req, Coach coach, String route) async {
  final res = req.response;
  final method = req.method;

  Future<Map<String, Object?>> body() async {
    final bytes = <int>[];
    await for (final chunk in req) {
      bytes.addAll(chunk);
      if (bytes.length > 1024 * 1024) throw CoachError('too_large', 'درخواست خیلی بزرگ است.', status: 413);
    }
    if (bytes.isEmpty) return {};
    final v = jsonDecode(utf8.decode(bytes));
    if (v is Map<String, Object?>) return v;
    if (v is List) return {'list': v};
    throw CoachError('bad_body', 'bad body');
  }

  void send(Object? value, {int status = 200}) {
    res.statusCode = status;
    res.headers
      ..contentType = ContentType.json
      ..set('cache-control', 'no-store');
    res.write(jsonEncode(value));
  }

  void html(String page) {
    res.statusCode = 200;
    res.headers
      ..contentType = ContentType.html
      ..set('cache-control', 'no-store');
    res.write(page);
  }

  String str(Map<String, Object?> b, String k) => b[k] is String ? (b[k] as String) : '';
  List<String> names(Map<String, Object?> b, String k) => [for (final x in (b[k] as List?) ?? const []) '$x'];

  try {
    switch ((method, route)) {
      case ('GET', 'status'):
        final s = await coach.settings();
        final date = parseDayKey(req.uri.queryParameters['date']);
        return send({
          'onboarded': s.raw['onboarded'] == true,
          'readiness': await coach.readiness(date: date),
          'person': coach.person,
          'settings': s.public,
          'usage': await coach.usage(),
          'checkin': await coach.todayCheckin(date: date),
          'plans': await coach.plans(),
          'gyms': await coach.gyms(),
          'proposals': await coach.proposals(date: date),
          'partnerAsks': (await coach.sharing())['asks'],
        });
      case ('GET', 'settings'):
        return send((await coach.settings()).public);
      case ('PUT', 'settings'):
        return send(await coach.updateSettings(await body()));
      case ('GET', 'usage'):
        return send(await coach.usage());
      case ('POST', 'checkin'):
        return send(await coach.checkin(await body()));
      case ('GET', 'checkins'):
        return send(await coach.store.readList('checkins'));
      case ('GET', 'plans'):
        return send(await coach.plans());
      case ('POST', 'plan/week'):
        final b = await body();
        return send(await coach.newWeek(note: str(b, 'note'), date: parseDayKey(b['date'])));
      case ('POST', 'plan/today'):
        final b = await body();
        return send(await coach.adjustToday(
            note: str(b, 'note'), gymId: b['gymId'] as String?, slot: str(b, 'slot'), date: parseDayKey(b['date'])));
      case ('GET', 'meals'):
        return send(await coach.meals());
      case ('POST', 'meals/week'):
        final b = await body();
        return send(await coach.newMeals(note: str(b, 'note'), date: parseDayKey(b['date'])));
      case ('GET', 'chat'):
        return send(await coach.chatLog());
      case ('POST', 'chat'):
        final b = await body();
        final cid = b['cid'] is String ? b['cid'] as String : null;
        final answer = coach.chat(str(b, 'text'),
            threadId: b['threadId'] as String?,
            photos: names(b, 'photos'),
            consent: b['consent'] == true,
            cid: cid,
            date: parseDayKey(b['date']),
            again: b['again'] == true);
        // With a name the phone can ask later, so no request is held open for minutes.
        return send(cid == null
            ? await answer
            : await answer.timeout(coach.chatWait, onTimeout: () => {'cid': cid, 'state': 'running'}));
      case ('GET', 'jobs'):
        return send({'list': await coach.jobList()});
      case ('POST', 'jobs'):
        final b = await body();
        return send(await coach.startJob(str(b, 'jid'), str(b, 'kind'), b));
      case ('POST', 'jobs/use'):
        return send(await coach.useDraft(str(await body(), 'jid')));
      case ('GET', 'cost'):
        final kind = req.uri.queryParameters['kind'] ?? '';
        if (!jobOps.containsKey(kind)) throw CoachError('bad_kind', 'این کار شناخته نشد.');
        return send({'kind': kind, 'cost': await coach.cost(kind)});
      case ('POST', 'ops'):
        final b = await body();
        return send(await coach.makeChange(str(b, 'gid'), b['index'] is int ? b['index'] as int : -1, b['op'],
            guard: b['guard'] is String ? b['guard'] as String : null, date: parseDayKey(b['date'])));
      case ('POST', 'ops/undo'):
        final b = await body();
        return send({'list': await coach.undoChange(str(b, 'gid'), redo: b['redo'] == true, force: b['force'] == true)});
      case ('GET', 'threads'):
        return send(await coach.threads());
      case ('POST', 'threads'):
        final b = await body();
        return send(await coach.newThread(title: str(b, 'title'), topic: str(b, 'topic')));
      case ('POST', 'intake'):
        return send(await coach.intake(await body()));
      case ('GET', 'tests'):
        return send({
          'list': await coach.tests(),
          'kinds': [for (final t in Coach.fitnessTests) {'key': t.$1, 'name': t.$2, 'unit': t.$3}],
        });
      case ('POST', 'tests'):
        return send(await coach.addTest(await body()));
      case ('GET', 'readiness'):
        return send(await coach.readiness());
      case ('POST', 'calories/applied'):
        await coach.caloriesApplied();
        return send({'ok': true});
      case ('POST', 'calories/check'):
        return send({'proposal': await coach.checkCalories(date: parseDayKey((await body())['date']))});
      case ('GET', 'proposals'):
        return send({'list': await coach.proposals(date: parseDayKey(req.uri.queryParameters['date']))});
      case ('POST', 'proposals/answer'):
        final b = await body();
        if (b['yes'] is! bool) throw CoachError('bad_answer', 'بله یا نه؟');
        return send({'proposal': await coach.answerProposal(str(b, 'id'), b['yes'] as bool, date: parseDayKey(b['date']))});
      case ('GET', 'sharing'):
        return send(await coach.sharing());
      case ('PUT', 'sharing'):
        return send(await coach.updateSharing(await body()));
      case ('POST', 'report/month'):
        return send(await coach.monthlyReport(date: parseDayKey((await body())['date'])));
      case ('GET', 'export/monthly'):
        return html(await coach.monthlyHtml());
      case ('GET', 'export/medical'):
        return html(await coach.medicalHtml());
      case ('GET', 'habits'):
        return send({
          ...await coach.habitsNow(date: parseDayKey(req.uri.queryParameters['date'])),
          'methods': Coach.quitMethods.keys.toList(),
        });
      case ('POST', 'habits/log'):
        await coach.logHabit(await body());
        // Not the date of the tap: that can be an earlier day.
        return send(await coach.habitsNow(date: parseDayKey(req.uri.queryParameters['date'])));
      case ('POST', 'habits/quit'):
        return send(await coach.startQuit(await body()));
      case ('POST', 'habits/quit/stop'):
        return send(await coach.stopQuit());
      case ('POST', 'habits/craving'):
        final b = await body();
        return send(await coach.craving(
            level: (b['level'] as num?)?.toInt() ?? 5, trigger: str(b, 'trigger'), note: str(b, 'note'), smoked: b['smoked'] == true, on: parseDayKey(b['date'])));
      case ('POST', 'habits/consult'):
        final list = await coach.threads();
        final found = list.where((t) => t['topic'] == 'smoking').firstOrNull;
        return send(found ?? await coach.newThread(title: 'مشاوره‌ی ترک سیگار', topic: 'smoking'));
      case ('POST', 'food/text'):
        return send(await coach.mealText(str(await body(), 'text')));
      case ('POST', 'food'):
        final b = await body();
        return send(await coach.mealPhoto(names(b, 'photos'), note: str(b, 'note'), consent: b['consent'] == true));
      case ('POST', 'plan/block'):
        final b = await body();
        return send(await coach.newBlock(weeks: (b['weeks'] as num?)?.toInt() ?? 8, note: str(b, 'note'), date: parseDayKey(b['date'])));
      case ('GET', 'board'):
        return send(await coach.board());
      case ('GET', 'stalls'):
        return send(await coach.stalls());
      case ('POST', 'body'):
        final b = await body();
        final photos = b['photos'] is Map ? (b['photos'] as Map).map((k, v) => MapEntry('$k', '$v')) : <String, String>{};
        return send(await coach.bodyAnalysis(photos, note: str(b, 'note'), consent: b['consent'] == true, date: parseDayKey(b['date'])));
      case ('GET', 'health'):
        return send(await coach.health());
      case ('PUT', 'health'):
        return send(await coach.updateHealth(await body()));
      case ('POST', 'health/blood'):
        final b = await body();
        return send(await coach.bloodTest(text: str(b, 'text'), photos: names(b, 'photos'), consent: b['consent'] == true));
      case ('GET', 'reports'):
        return send(await coach.reports());
      case ('POST', 'report/week'):
        return send(await coach.weeklyReport(date: parseDayKey((await body())['date'])));
      case ('POST', 'set'):
        return send(await coach.setTip(await body()));
      case ('GET', 'memory'):
        return send(await coach.memory());
      case ('PUT', 'memory'):
        return send(await coach.editMemory(await body()));
      case ('POST', 'memory/accept'):
        return send(await coach.acceptSuggestions(((await body())['items'] as List?) ?? const []));
      case ('GET', 'push'):
        return send(await coach.pushStatus());
      case ('PUT', 'push/reminders'):
        return send(await coach.saveReminders(await body()));
      case ('POST', 'push/subscribe'):
        return send(await coach.subscribe(await body()));
      case ('POST', 'push/unsubscribe'):
        return send(await coach.unsubscribe(str(await body(), 'endpoint')));
      case ('POST', 'push/test'):
        final n = await coach.notify('مربی هوشمند', 'نوتیف‌ها کار می‌کنند ✅', tag: 'test', url: './?open=coach/notify');
        return send({'sent': n});
      case ('GET', 'gyms'):
        return send(await coach.gyms());
      case ('PUT', 'gyms'):
        final b = await body();
        return send(await coach.putGyms((b['list'] as List?) ?? (b['gyms'] as List?) ?? const []));
    }
    if (method == 'GET' && route.startsWith('chat/')) return send(await coach.chatAnswer(Uri.decodeComponent(route.substring(5))));
    if (method == 'GET' && route.startsWith('jobs/')) return send(await coach.job(Uri.decodeComponent(route.substring(5))));
    if (route.startsWith('threads/')) {
      final id = route.substring(8);
      switch (method) {
        case 'GET':
          return send(await coach.thread(id));
        case 'PUT':
          await coach.renameThread(id, str(await body(), 'title'));
          return send({'ok': true});
        case 'DELETE':
          await coach.deleteThread(id);
          return send({'ok': true});
      }
    }
    send({'error': 'not found'}, status: HttpStatus.notFound);
  } on CoachError catch (e) {
    send({'error': e.code, 'message': e.message}, status: e.status);
  } on LlmException catch (e) {
    // Not the provider's own text: it can quote the key or the person's message.
    final auth = e.status == 401 || e.status == 403;
    final admin = coach.access.isAdmin;
    send({
      'error': auth ? 'bad_key' : 'ai_error',
      'message': auth
          ? (admin ? 'کلید هوش مصنوعی معتبر نیست.' : 'هوش مصنوعی فعلاً در دسترس نیست؛ به مدیر بگویید.')
          : 'ارتباط با سرویس هوش مصنوعی برقرار نشد. دوباره امتحان کنید.',
      if (admin && e.status != null) 'detail': 'HTTP ${e.status}',
    }, status: auth ? 412 : 502);
  } on FormatException {
    send({'error': 'bad_json'}, status: HttpStatus.badRequest);
  }
}
