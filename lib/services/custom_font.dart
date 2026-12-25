import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'font_digits.dart';
import 'server/server_link.dart';

/// Loads the fonts the server owner put in `<data>/fonts` (for example a licensed Persian font) and makes them
/// the app's Persian font. Without them the bundled Vazirmatn is used.
abstract final class CustomFont {
  static const family = 'ServerFont';

  /// The same font with its Persian digits also standing in for Latin ones, used when the app is in Persian.
  static const persianFamily = 'ServerFontFa';

  static Future<void> load() async {
    final link = ServerLink.instance;
    if (!kIsWeb || !link.available) return;
    try {
      final (status, list) = await link.callJson('GET', 'api/fonts').timeout(const Duration(seconds: 5));
      if (status != 200 || list is! List || list.isEmpty) return;
      final loader = FontLoader(family);
      final persian = FontLoader(persianFamily);
      var allPersian = true;
      var added = 0;
      for (final f in list.whereType<Map>()) {
        final bytes = await link.fetchBytes('api/fonts/${Uri.encodeComponent('${f['file']}')}').timeout(const Duration(seconds: 10));
        if (bytes == null || bytes.isEmpty) continue;
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        final remapped = withPersianDigits(bytes);
        if (remapped == null) {
          allPersian = false;
        } else {
          persian.addFont(Future.value(ByteData.sublistView(remapped)));
        }
        added++;
      }
      if (added == 0) return;
      await loader.load();
      AppTheme.persian = family;
      if (allPersian) {
        await persian.load();
        AppTheme.persianNumerals = persianFamily;
      }
    } catch (e) {
      debugPrint('CustomFont: ${jsonEncode('$e')}');
    }
  }
}
