import 'package:flutter/foundation.dart' show visibleForTesting;

import 'server/server_link.dart';

/// A failed coach call, with a Persian message from the server when there is one.
class CoachFailure implements Exception {
  CoachFailure(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Talks to `/api/coach/*` on the self-hosted server.
class CoachApi {
  CoachApi._();
  static final CoachApi instance = CoachApi._();

  ServerLink get _link => ServerLink.instance;

  bool get available => _link.available;

  /// Answers instead of the server in tests: method, path, body, then status and decoded answer.
  @visibleForTesting
  Future<(int, Object?)> Function(String method, String path, Object? body)? fake;

  Future<(int, Object?)> _send(String method, String path, [Object? body]) =>
      fake?.call(method, path, body) ?? _link.callJson(method, path, body);

  Future<Object?> _call(String method, String path, [Object? body]) async {
    if (!_link.available) {
      throw CoachFailure('offline', 'مربی هوشمند فقط وقتی اپ به سرور وصل است کار می‌کند.');
    }
    final (status, json) = await _send(method, 'api/coach/$path', body);
    if (status >= 200 && status < 300) return json;
    if (status == 0) throw CoachFailure('network', 'اتصال به سرور برقرار نشد.');
    if (json is Map && json['message'] is String) throw CoachFailure('${json['error']}', json['message'] as String);
    throw CoachFailure('http_$status', 'خطای سرور ($status).');
  }

  Future<Map<String, dynamic>> _map(String method, String path, [Object? body]) async {
    final v = await _call(method, path, body);
    return v is Map<String, dynamic> ? v : <String, dynamic>{};
  }

  Future<List<dynamic>> _list(String method, String path, [Object? body]) async {
    final v = await _call(method, path, body);
    return v is List ? v : const [];
  }

  /// [date] is the app's own day ('YYYY-MM-DD'), which can differ from the server's around midnight.
  Future<Map<String, dynamic>> status({String? date}) => _map('GET', date == null ? 'status' : 'status?date=$date');
  Future<Map<String, dynamic>> settings() => _map('GET', 'settings');
  Future<Map<String, dynamic>> saveSettings(Map<String, Object?> body) => _map('PUT', 'settings', body);
  Future<Map<String, dynamic>> usage() => _map('GET', 'usage');

  Future<Map<String, dynamic>> checkin(Map<String, Object?> body) => _map('POST', 'checkin', body);
  Future<List<dynamic>> checkins() => _list('GET', 'checkins');

  Future<Map<String, dynamic>> plans() => _map('GET', 'plans');
  Future<Map<String, dynamic>> newWeek({String note = ''}) => _map('POST', 'plan/week', {'note': note});
  Future<Map<String, dynamic>> adjustToday({String note = '', String? gymId, String slot = 'single', String? date}) =>
      _map('POST', 'plan/today', {'note': note, 'gymId': ?gymId, 'slot': slot, 'date': ?date});

  Future<Map<String, dynamic>> meals() => _map('GET', 'meals');
  Future<Map<String, dynamic>> newMeals({String note = ''}) => _map('POST', 'meals/week', {'note': note});

  Future<List<dynamic>> chatLog() => _list('GET', 'chat');
  Future<Map<String, dynamic>> chat(String text, {String? threadId, List<String> photos = const [], bool consent = false}) =>
      _map('POST', 'chat', {'text': text, 'threadId': ?threadId, 'photos': photos, 'consent': consent});
  Future<List<dynamic>> threads() => _list('GET', 'threads');
  Future<Map<String, dynamic>> newThread({String title = ''}) => _map('POST', 'threads', {'title': title});
  Future<Map<String, dynamic>> thread(String id) => _map('GET', 'threads/$id');
  Future<void> renameThread(String id, String title) => _call('PUT', 'threads/$id', {'title': title});
  Future<void> deleteThread(String id) => _call('DELETE', 'threads/$id');

  Future<Map<String, dynamic>> foodPhoto(List<String> photos, {String note = '', required bool consent}) =>
      _map('POST', 'food', {'photos': photos, 'note': note, 'consent': consent});
  Future<Map<String, dynamic>> newBlock({int weeks = 8, String note = ''}) =>
      _map('POST', 'plan/block', {'weeks': weeks, 'note': note});
  Future<Map<String, dynamic>> habits() => _map('GET', 'habits');
  Future<Map<String, dynamic>> logHabit(Map<String, Object?> body) => _map('POST', 'habits/log', body);
  Future<Map<String, dynamic>> startQuit(Map<String, Object?> body) => _map('POST', 'habits/quit', body);
  Future<Map<String, dynamic>> stopQuit() => _map('POST', 'habits/quit/stop');
  Future<Map<String, dynamic>> craving(Map<String, Object?> body) => _map('POST', 'habits/craving', body);
  Future<Map<String, dynamic>> smokingConsult() => _map('POST', 'habits/consult');
  Future<Map<String, dynamic>> foodText(String text) => _map('POST', 'food/text', {'text': text});
  Future<Map<String, dynamic>> readiness() => _map('GET', 'readiness');
  Future<Map<String, dynamic>> intake(Map<String, Object?> body) => _map('POST', 'intake', body);
  Future<Map<String, dynamic>> tests() => _map('GET', 'tests');
  Future<List<dynamic>> addTest(Map<String, Object?> body) => _list('POST', 'tests', body);
  Future<Map<String, dynamic>> monthlyReport() => _map('POST', 'report/month');
  Future<Map<String, dynamic>> caloriesApplied() => _map('POST', 'calories/applied');
  Future<Map<String, dynamic>> challenges() => _map('GET', 'challenges');
  Future<Map<String, dynamic>> newChallenge(Map<String, Object?> body) => _map('POST', 'challenges', body);
  Future<Map<String, dynamic>> joinChallenge(String id, {bool leave = false}) =>
      _map('POST', leave ? 'challenges/leave' : 'challenges/join', {'id': id});

  /// Admin only (403 for everyone else).
  Future<Map<String, dynamic>> people() async {
    final (status, json) = await _send('GET', 'api/admin/people');
    if (status == 0 || status >= 500) throw CoachFailure('network', 'اتصال به سرور برقرار نشد.');
    if (status != 200 || json is! Map<String, dynamic>) throw CoachFailure('not_admin', '');
    return json;
  }

  Future<Map<String, dynamic>> personAction(String action, String name) async {
    final (status, json) = await _send('POST', 'api/admin/people/$action', {'name': name});
    if (status != 200 || json is! Map<String, dynamic>) throw CoachFailure('admin', 'انجام نشد.');
    return json;
  }

  String pageUrl(String path) => _link.pageUrl(path);

  Future<List<dynamic>> stalls() => _list('GET', 'stalls');
  Future<List<dynamic>> board() => _list('GET', 'board');

  Future<Map<String, dynamic>> bodyAnalysis(Map<String, String> photos, {String note = '', required bool consent}) =>
      _map('POST', 'body', {'photos': photos, 'note': note, 'consent': consent});

  Future<Map<String, dynamic>> health() => _map('GET', 'health');
  Future<Map<String, dynamic>> saveHealth(Map<String, Object?> body) => _map('PUT', 'health', body);
  Future<Map<String, dynamic>> bloodTest({String text = '', List<String> photos = const [], bool consent = false}) =>
      _map('POST', 'health/blood', {'text': text, 'photos': photos, 'consent': consent});

  Future<Map<String, dynamic>> reports() => _map('GET', 'reports');
  Future<Map<String, dynamic>> weeklyReport() => _map('POST', 'report/week');

  Future<Map<String, dynamic>> setTip(Map<String, Object?> body) => _map('POST', 'set', body);

  Future<Map<String, dynamic>> memory() => _map('GET', 'memory');
  Future<Map<String, dynamic>> editMemory(Map<String, Object?> body) => _map('PUT', 'memory', body);

  Future<Map<String, dynamic>> pushStatus() => _map('GET', 'push');
  Future<Map<String, dynamic>> saveReminders(Map<String, Object?> body) => _map('PUT', 'push/reminders', body);
  Future<Map<String, dynamic>> subscribePush(Map<String, Object?> sub) => _map('POST', 'push/subscribe', sub);
  Future<Map<String, dynamic>> unsubscribePush(String endpoint) => _map('POST', 'push/unsubscribe', {'endpoint': endpoint});
  Future<Map<String, dynamic>> testPush() => _map('POST', 'push/test');

  Future<List<dynamic>> gyms() => _list('GET', 'gyms');
  Future<List<dynamic>> saveGyms(List<Map<String, Object?>> gyms) => _list('PUT', 'gyms', gyms);
}
