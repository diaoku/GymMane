bool get pushSupported => false;

bool get installedApp => false;

bool get isIos => false;

String get permission => 'unsupported';

Future<Object> subscribePush(String serverKey) async => 'unsupported';

Future<String?> unsubscribePush() async => null;

String? takeOpen() => null;

void listenOpen(void Function(String page) open) {}
