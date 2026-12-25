import 'dart:typed_data';

import 'transport.dart';

bool get transportAvailable => false;

Future<Reply> send(String method, String path,
        {Uint8List? body, Map<String, String> headers = const {}, Duration? timeout}) async =>
    const Reply.failed();

String mediaUrl(String name) => '';

String pageUrl(String path) => '';

String? get personName => null;

bool get fromServer => false;

void signOut() {}

void signIn() {}

void onPageVisible(void Function() callback) {}

void onPageHidden(void Function() callback) {}

void onConnection({required void Function() back, required void Function() lost}) {}

void beforeLeave(void Function() callback) {}

void keepStorage() {}

String fileUrl(String name, Uint8List bytes) => '';

void download(String name, Uint8List bytes, String mime) {}
