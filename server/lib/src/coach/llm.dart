import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// One image sent to the model (already base64 encoded).
class LlmImage {
  const LlmImage(this.mediaType, this.base64Data);

  final String mediaType;
  final String base64Data;
}

class LlmMessage {
  const LlmMessage(this.role, this.text, {this.images = const []});

  /// `user` or `assistant`.
  final String role;
  final String text;
  final List<LlmImage> images;
}

class LlmRequest {
  const LlmRequest({
    required this.model,
    required this.system,
    required this.messages,
    this.stableContext = '',
    this.schema,
    this.maxTokens = 16000,
    this.effort = 'high',
    this.timeout = const Duration(minutes: 10),
  });

  final String model;

  /// Fixed instructions (cached).
  final String system;

  /// Slow-changing per-person context such as the coach memory (cached after [system]).
  final String stableContext;
  final List<LlmMessage> messages;

  /// JSON Schema the answer must follow. Null for free text.
  final Map<String, Object?>? schema;
  final int maxTokens;
  final String effort;

  /// For the whole call, from the connection to the last byte.
  final Duration timeout;

  /// Tokens of the whole request, rather too many than too few: it is reserved before the call. Persian takes
  /// about one token for two letters, English one for four, but every digit and sign may be one of its own. A
  /// gateway gets the schema twice.
  int get inputEstimate {
    var n = 0.0;
    void add(String text, [int times = 1]) {
      var plain = 0;
      for (final c in text.codeUnits) {
        if (c == 32 || (c | 32) >= 97 && (c | 32) <= 122) plain++;
      }
      n += times * (plain / 3 + (text.length - plain));
    }

    add(system);
    add(stableContext);
    if (schema != null) add(jsonEncode(schema), 2);
    for (final m in messages) {
      add(m.text);
      n += 10 + 5000 * m.images.length;
    }
    return n.ceil() + 100;
  }
}

class LlmUsage {
  const LlmUsage({this.input = 0, this.output = 0, this.cacheRead = 0, this.cacheWrite = 0});

  final int input;
  final int output;
  final int cacheRead;
  final int cacheWrite;

  int get total => input + output + cacheRead + cacheWrite;

  Map<String, Object?> toJson() => {'in': input, 'out': output, 'cr': cacheRead, 'cw': cacheWrite};
}

class LlmReply {
  const LlmReply(this.text, this.usage, {this.model = '', this.refused = false});

  final String text;
  final LlmUsage usage;
  final String model;
  final bool refused;

  Object? get json {
    var t = text.trim();
    if (t.startsWith('```')) {
      t = t.replaceFirst(RegExp(r'^```[a-zA-Z]*\s*'), '').replaceFirst(RegExp(r'```\s*$'), '');
    }
    try {
      return jsonDecode(t);
    } catch (_) {
      final a = t.indexOf('{');
      final b = t.lastIndexOf('}');
      if (a >= 0 && b > a) {
        try {
          return jsonDecode(t.substring(a, b + 1));
        } catch (_) {}
      }
      return null;
    }
  }
}

class LlmException implements Exception {
  LlmException(this.message, {this.status, this.unsent = false});

  /// May quote the provider's answer, so it is neither logged nor sent to the browser.
  final String message;
  final int? status;

  /// The request never reached the provider.
  final bool unsent;

  /// Not billed: never sent, or answered with an error. After a timeout, also one of a server in between, the model
  /// may have worked.
  bool get free => unsent || (status != null && status! >= 400 && !const {408, 504, 522, 524}.contains(status));

  @override
  String toString() => 'LlmException($status): $message';
}

abstract class LlmProvider {
  String get id;

  Future<LlmReply> complete(LlmRequest request);

  static Future<Map<String, Object?>> postJson(Uri url, Map<String, String> headers, Map<String, Object?> body,
      {Duration timeout = const Duration(minutes: 10)}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
    final spent = Stopwatch()..start();
    Duration left() => timeout > spent.elapsed ? timeout - spent.elapsed : Duration.zero;
    var sent = false;
    try {
      final req = await client.postUrl(url).timeout(left());
      req.headers.contentType = ContentType.json;
      try {
        headers.forEach(req.headers.set);
      } on FormatException {
        throw LlmException('header', unsent: true); // a key with a character that cannot be sent
      }
      sent = true;
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(left());
      final text = await res.transform(utf8.decoder).join().timeout(left());
      Object? decoded;
      try {
        decoded = jsonDecode(text);
      } catch (_) {}
      if (res.statusCode >= 400) {
        final msg = decoded is Map ? jsonEncode(decoded['error'] ?? decoded) : text;
        throw LlmException(msg.length > 500 ? msg.substring(0, 500) : msg, status: res.statusCode);
      }
      if (decoded is! Map<String, Object?>) throw LlmException('bad response');
      // Some gateways answer 200 and put the error of the provider inside.
      final error = decoded['error'], choices = decoded['choices'];
      if (error != null && !(choices is List && choices.isNotEmpty)) {
        final code = error is Map ? error['code'] : null, msg = jsonEncode(error);
        throw LlmException(msg.length > 500 ? msg.substring(0, 500) : msg, status: code is int && code >= 400 && code < 600 ? code : 502);
      }
      return decoded;
    } on TimeoutException {
      throw LlmException('timeout', unsent: !sent);
    } on IOException {
      throw LlmException('network', unsent: !sent);
    } finally {
      client.close(force: true);
    }
  }
}

/// Claude Messages API over raw HTTP (Dart has no official Anthropic SDK).
class AnthropicProvider implements LlmProvider {
  AnthropicProvider(this.apiKey, {Uri? base}) : base = base ?? Uri.parse('https://api.anthropic.com');

  final String apiKey;
  final Uri base;

  @override
  String get id => 'anthropic';

  static const _fallbackModels = {'claude-opus-5-5', 'claude-sonnet-5-5', 'claude-fable-5-2', 'claude-opus-5'};

  @override
  Future<LlmReply> complete(LlmRequest r) async {
    final system = <Map<String, Object?>>[
      {'type': 'text', 'text': r.system},
      if (r.stableContext.isNotEmpty) {'type': 'text', 'text': r.stableContext},
    ];
    system.last['cache_control'] = {'type': 'ephemeral'};
    final fallback = _fallbackModels.contains(r.model);
    final body = <String, Object?>{
      'model': r.model,
      'max_tokens': r.maxTokens,
      'system': system,
      'output_config': {
        'effort': r.effort,
        if (r.schema != null) 'format': {'type': 'json_schema', 'schema': r.schema},
      },
      if (fallback) 'fallbacks': 'default',
      'messages': [
        for (final m in r.messages)
          {
            'role': m.role,
            'content': [
              for (final img in m.images)
                {
                  'type': 'image',
                  'source': {'type': 'base64', 'media_type': img.mediaType, 'data': img.base64Data},
                },
              {'type': 'text', 'text': m.text},
            ],
          },
      ],
    };
    final json = await LlmProvider.postJson(base.resolve('/v1/messages'), {
      'x-api-key': apiKey,
      'anthropic-version': '2026-10-21',
      if (fallback) 'anthropic-beta': 'server-side-fallback-2026-07-01',
    }, body, timeout: r.timeout);
    final text = StringBuffer();
    for (final block in (json['content'] as List? ?? const [])) {
      if (block is Map && block['type'] == 'text') text.write(block['text']);
    }
    final u = json['usage'] as Map? ?? const {};
    return LlmReply(
      text.toString(),
      LlmUsage(
        input: (u['input_tokens'] as num?)?.toInt() ?? 0,
        output: (u['output_tokens'] as num?)?.toInt() ?? 0,
        cacheRead: (u['cache_read_input_tokens'] as num?)?.toInt() ?? 0,
        cacheWrite: (u['cache_creation_input_tokens'] as num?)?.toInt() ?? 0,
      ),
      model: '${json['model'] ?? r.model}',
      refused: json['stop_reason'] == 'refusal',
    );
  }
}

/// OpenAI Chat Completions, also used for OpenAI-compatible gateways such as Jarvis.
class OpenAiProvider implements LlmProvider {
  OpenAiProvider(this.apiKey, {Uri? base, this.name = 'openai', this.gateway = false})
      : base = base ?? Uri.parse('https://api.openai.com');

  final String apiKey;
  final Uri base;
  final String name;

  /// A gateway forwards to many model families: the schema also goes in the prompt, and a
  /// request the model rejects because of `response_format` is sent again without it.
  final bool gateway;

  @override
  String get id => name;

  @override
  Future<LlmReply> complete(LlmRequest r) async {
    try {
      return await _complete(r, structured: true);
    } on LlmException catch (e) {
      if (!gateway || r.schema == null || e.status != 400) rethrow;
      return _complete(r, structured: false);
    }
  }

  Future<LlmReply> _complete(LlmRequest r, {required bool structured}) async {
    final schemaText = r.schema != null && (gateway || !structured)
        ? '\n\nReply with one JSON object only, no markdown, that follows this JSON Schema exactly '
            '(every field present):\n${jsonEncode(r.schema)}'
        : '';
    final body = <String, Object?>{
      'model': r.model,
      'max_completion_tokens': r.maxTokens,
      'messages': [
        {'role': 'system', 'content': [r.system, if (r.stableContext.isNotEmpty) r.stableContext].join('\n\n')},
        for (final (i, m) in r.messages.indexed)
          {
            'role': m.role,
            'content': [
              {'type': 'text', 'text': i == r.messages.length - 1 ? '${m.text}$schemaText' : m.text},
              for (final img in m.images)
                {
                  'type': 'image_url',
                  'image_url': {'url': 'data:${img.mediaType};base64,${img.base64Data}', 'detail': 'high'},
                },
            ],
          },
      ],
      if (r.schema != null && structured)
        'response_format': {
          'type': 'json_schema',
          'json_schema': {'name': 'answer', 'schema': r.schema},
        },
    };
    final json = await LlmProvider.postJson(
        base.resolve('/v1/chat/completions'), {'authorization': 'Bearer $apiKey'}, body, timeout: r.timeout);
    final choice = (json['choices'] as List?)?.firstOrNull as Map?;
    final msg = choice?['message'] as Map?;
    final u = json['usage'] as Map? ?? const {};
    final cached = ((u['prompt_tokens_details'] as Map?)?['cached_tokens'] as num?)?.toInt() ?? 0;
    return LlmReply(
      '${msg?['content'] ?? ''}',
      LlmUsage(
        input: ((u['prompt_tokens'] as num?)?.toInt() ?? 0) - cached,
        output: (u['completion_tokens'] as num?)?.toInt() ?? 0,
        cacheRead: cached,
      ),
      model: '${json['model'] ?? r.model}',
      refused: msg?['refusal'] != null,
    );
  }
}

/// Google Gemini generateContent.
class GeminiProvider implements LlmProvider {
  GeminiProvider(this.apiKey, {Uri? base}) : base = base ?? Uri.parse('https://generativelanguage.googleapis.com');

  final String apiKey;
  final Uri base;

  @override
  String get id => 'gemini';

  @override
  Future<LlmReply> complete(LlmRequest r) async {
    final body = <String, Object?>{
      'systemInstruction': {
        'parts': [
          {'text': [r.system, if (r.stableContext.isNotEmpty) r.stableContext].join('\n\n')},
        ],
      },
      'contents': [
        for (final m in r.messages)
          {
            'role': m.role == 'assistant' ? 'model' : 'user',
            'parts': [
              for (final img in m.images) {'inlineData': {'mimeType': img.mediaType, 'data': img.base64Data}},
              {'text': m.text},
            ],
          },
      ],
      'generationConfig': {
        'maxOutputTokens': r.maxTokens,
        if (r.schema != null) 'responseMimeType': 'application/json',
        if (r.schema != null) 'responseJsonSchema': r.schema,
      },
    };
    final json = await LlmProvider.postJson(
        base.resolve('/v1beta/models/${r.model}:generateContent'), {'x-goog-api-key': apiKey}, body, timeout: r.timeout);
    final cand = (json['candidates'] as List?)?.firstOrNull as Map?;
    final parts = ((cand?['content'] as Map?)?['parts'] as List?) ?? const [];
    final u = json['usageMetadata'] as Map? ?? const {};
    final cached = (u['cachedContentTokenCount'] as num?)?.toInt() ?? 0;
    return LlmReply(
      parts.whereType<Map>().map((p) => p['text'] ?? '').join(),
      LlmUsage(
        input: ((u['promptTokenCount'] as num?)?.toInt() ?? 0) - cached,
        output: ((u['candidatesTokenCount'] as num?)?.toInt() ?? 0) + ((u['thoughtsTokenCount'] as num?)?.toInt() ?? 0),
        cacheRead: cached,
      ),
      model: r.model,
      refused: cand?['finishReason'] == 'SAFETY',
    );
  }
}

/// Answers from a callback; used by tests and when no key is configured.
class FakeProvider implements LlmProvider {
  FakeProvider(this.answer);

  final FutureOr<String> Function(LlmRequest request) answer;
  final List<LlmRequest> seen = [];

  @override
  String get id => 'fake';

  @override
  Future<LlmReply> complete(LlmRequest request) async {
    seen.add(request);
    return LlmReply(await answer(request), const LlmUsage(input: 10, output: 10), model: request.model);
  }
}

/// Price per million tokens: input, output, cache read, cache write, in [currency] (USD or IRT, toman).
class Price {
  const Price(this.input, this.output, this.cacheRead, this.cacheWrite, {this.currency = 'USD'});

  /// One rate for every token, as Jarvis bills.
  const Price.flat(double perMillion, {this.currency = 'IRT'})
      : input = perMillion,
        output = perMillion,
        cacheRead = perMillion,
        cacheWrite = perMillion;

  final double input;
  final double output;
  final double cacheRead;
  final double cacheWrite;
  final String currency;

  /// The most a call with this input and output can cost.
  double highest(int inputTokens, int outputTokens) =>
      (inputTokens * max(input, max(cacheRead, cacheWrite)) + outputTokens * output) / 1e6;

  double cost(LlmUsage u) =>
      (u.input * input + u.output * output + u.cacheRead * cacheRead + u.cacheWrite * cacheWrite) / 1e6;
}

const prices = <String, Price>{
  'claude-opus-5-5': Price(4, 20, 0.20, 5),
  'claude-sonnet-5-5': Price(2, 10, 0.10, 2.5),
  'claude-haiku-5-5': Price(0.10, 0.50, 0.01, 0.125),
  'claude-fable-5-2': Price(8, 40, 0.20, 10),
};

/// Unknown models are priced like the most expensive Claude Opus so the budget errs on the safe side.
/// Jarvis bills every token of every model at the plan rate (toman per million tokens).
Price priceOf(String model, {String provider = '', double? tomanPerMillion}) {
  if (provider == 'jarvis') return Price.flat(tomanPerMillion ?? jarvisTomanPerMillion);
  return prices[model] ?? const Price(5, 25, 0.5, 6.25);
}

/// "Jarvis Advanced" plan: 911,000 toman for 7,500,000 tokens.
const jarvisTomanPerMillion = 121467.0;

final jarvisBase = Uri.parse('https://api.jarvis.you');

/// The models a provider offers in the settings screen, first is the default.
const providerModels = <String, List<String>>{
  'jarvis': ['GPT_3_1_ASTRA', 'CLAUDE_OPUS_5_5', 'CLAUDE_FABLE_5_2', 'GEMINI_4_NEON', 'GPT_6_2_ASTRA'],
  'anthropic': ['claude-opus-5-5', 'claude-sonnet-5-5', 'claude-haiku-5-5', 'claude-fable-5-2'],
  'openai': ['gpt-5', 'gpt-5-mini'],
  'gemini': ['gemini-2.5-pro', 'gemini-2.5-flash'],
};

/// Readable names for model ids that are not self-explanatory.
const modelLabels = <String, String>{
  'GPT_3_1_ASTRA': 'GPT 6.3 Astra',
  'GPT_6_2_ASTRA': 'GPT-6.2 Astra',
  'CLAUDE_OPUS_5_5': 'Claude Opus 5.5',
  'CLAUDE_FABLE_5_2': 'Claude Fable 5.2',
  'GEMINI_4_NEON': 'Gemini 4 Neon',
};

/// Default model for each coach task, per provider (the first of the list when missing).
const taskDefaults = <String, Map<String, String>>{
  'jarvis': {
    'plan': 'GPT_3_1_ASTRA',
    'meals': 'GPT_3_1_ASTRA',
    'chat': 'GPT_3_1_ASTRA',
    'vision': 'GPT_3_1_ASTRA',
    'review': 'GEMINI_4_NEON',
  },
  'anthropic': {'review': 'claude-sonnet-5-5'},
  'openai': {'review': 'gpt-5-mini'},
  'gemini': {'review': 'gemini-2.5-flash'},
};
