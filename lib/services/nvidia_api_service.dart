import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

import '../nvidia_defaults.dart';
import 'settings_service.dart';

/// Streamed delta token with timing and reasoning indicator.
class StreamToken {
  final String text;
  final Duration elapsed;
  final bool isFirstToken;
  final bool isReasoning;

  const StreamToken({
    required this.text,
    required this.elapsed,
    this.isFirstToken = false,
    this.isReasoning = false,
  });
}

/// Enforce the chosen response length before speech and chat diverge.
/// Wait for whitespace after punctuation so a decimal split across tokens
/// is not cut short. Only runs on explicit one-sentence revisions.
Stream<StreamToken> singleSentence(Stream<StreamToken> stream) async* {
  var text = '';
  var reasoning = false;
  final open = RegExp(r'<(?:think|thinking|reasoning)>');
  final close = RegExp(r'</(?:think|thinking|reasoning)>');
  final boundary = RegExp(r"""[.?!।]+["”’']*(?=\s)""");
  final abbreviation = RegExp(
      r'(?:(?:^|\s)(?:Mr|Mrs|Ms|Dr|Prof|St)|(?:^|\s)(?:[A-Za-z]\.)*[A-Za-z])\.$');
  await for (final token in stream) {
    if (token.isReasoning) {
      yield token;
      continue;
    }
    if (open.hasMatch(token.text)) reasoning = true;
    if (reasoning) {
      if (close.hasMatch(token.text)) reasoning = false;
      yield token;
      continue;
    }
    final start = text.length;
    text += token.text;
    for (final match in boundary.allMatches(text, start > 3 ? start - 3 : 0)) {
      if (abbreviation.hasMatch(text.substring(0, match.end))) continue;
      if (match.end > start) {
        yield StreamToken(
            text: text.substring(start, match.end),
            elapsed: token.elapsed,
            isFirstToken: token.isFirstToken);
      }
      return;
    }
    yield token;
  }
}

/// Result of a completed or timed streaming request.
class SpeedTestResult {
  final String modelId;
  final Duration? timeToFirstToken; // first visible token
  final Duration? timeToFirstSentence;
  final Duration? totalTime;
  final int tokenCount;
  final double tokensPerSecond;
  final bool thinksFirst;
  final bool retriedWithoutExtra;
  final String? error;

  const SpeedTestResult({
    required this.modelId,
    this.timeToFirstToken,
    this.timeToFirstSentence,
    this.totalTime,
    this.tokenCount = 0,
    this.tokensPerSecond = 0,
    this.thinksFirst = false,
    this.retriedWithoutExtra = false,
    this.error,
  });
}

class NvidiaApiService {
  final http.Client _client;

  NvidiaApiService({http.Client? client}) : _client = client ?? http.Client();

  /// Normalize base URL and resolve path.
  static String resolveUrl(String baseUrl, String endpoint) {
    var base = baseUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final cleanEndpoint = endpoint.startsWith('/') ? endpoint : '/$endpoint';
    return '$base$cleanEndpoint';
  }

  /// Build request body matching desktop J.A.R.V.I.S. specifications.
  static Map<String, dynamic> buildRequestBody({
    required String model,
    required List<ChatMessage> messages,
    String systemPrompt = kDefaultSystemPrompt,
    double temperature = kDefaultTemperature,
    double topP = kDefaultTopP,
    int maxTokens = kDefaultMaxTokens,
    bool stream = kDefaultStream,
    String extraFieldsJson = kDefaultExtraFields,
    int maxTurns = 8,
  }) {
    final payloadMessages = <Map<String, String>>[];

    // 1. Prepend System Prompt as messages[0] with role 'system'
    if (systemPrompt.isNotEmpty) {
      payloadMessages.add({
        'role': 'system',
        'content': systemPrompt,
      });
    }

    // Count actual user turns. Starting on an orphaned assistant answer
    // can anchor a new request to an unrelated or interrupted conversation.
    final history = messages.where((m) => m.includeInContext).toList();
    var first = 0;
    var turns = 0;
    for (int i = history.length - 1; i >= 0; i--) {
      if (history[i].role == 'user' && ++turns >= maxTurns) {
        first = i;
        break;
      }
    }
    for (final m in history.skip(first)) {
      payloadMessages.add({
        'role': m.role,
        'content': m.contextText,
      });
    }

    final body = <String, dynamic>{
      'model': model,
      'messages': payloadMessages,
      'max_tokens': maxTokens,
      'temperature': temperature,
      'top_p': topP,
      'stream': stream,
    };

    // 3. Merge extra request fields (desktop sends chat_template_kwargs.thinking = false)
    if (extraFieldsJson.trim().isNotEmpty) {
      try {
        final extra = jsonDecode(extraFieldsJson) as Map<String, dynamic>;
        extra.remove('messages');
        body.addAll(extra);
      } catch (_) {
        // Silently skip malformed JSON
      }
    }

    return body;
  }

  /// Sanitized user-friendly error formatter that never exposes keys.
  static String formatHttpError(
      int statusCode, String? body, Map<String, String>? headers) {
    if (statusCode == 401 || statusCode == 403) {
      return 'Authentication failed ($statusCode). Please verify your NVIDIA API key in Settings.';
    }
    if (statusCode == 429) {
      final retryAfter = headers?['retry-after'];
      if (retryAfter != null && retryAfter.isNotEmpty) {
        return 'Rate limit reached (429). Please retry in $retryAfter seconds.';
      }
      return 'Rate limit reached (429). NVIDIA free endpoints are congested; please wait a moment.';
    }
    if (statusCode == 404 || statusCode == 410) {
      return 'Model retired or not available ($statusCode).';
    }
    if (statusCode == 402) {
      return 'Payment required or credits exhausted (402).';
    }
    if (statusCode == 400 || statusCode == 422) {
      return 'Request rejected ($statusCode). The selected model may not support current request fields.';
    }
    return 'Server returned status $statusCode. Please try again.';
  }

  /// Test connection with a tiny request. Never exposes the key in messages.
  Future<Duration> testConnection({
    required String apiKey,
    String baseUrl = kDefaultBaseUrl,
    String model = kDefaultModel,
  }) async {
    final url = resolveUrl(baseUrl, '/chat/completions');
    final body = {
      'model': model,
      'messages': [
        {'role': 'user', 'content': 'hi'}
      ],
      'max_tokens': 1,
      'stream': false,
    };

    final request = http.Request('POST', Uri.parse(url))
      ..headers.addAll({
        'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      })
      ..body = jsonEncode(body);

    final sw = Stopwatch()..start();
    try {
      final response =
          await _client.send(request).timeout(const Duration(seconds: 15));
      sw.stop();
      if (response.statusCode != 200) {
        final errText = await response.stream.bytesToString();
        throw Exception(
            formatHttpError(response.statusCode, errText, response.headers));
      }
      return sw.elapsed;
    } on TimeoutException {
      throw Exception(
          'Connection timed out after 15 seconds. Check network and endpoint.');
    } catch (e) {
      if (e is Exception &&
          (e.toString().contains('Authentication') ||
              e.toString().contains('Rate limit') ||
              e.toString().contains('401') ||
              e.toString().contains('403'))) {
        rethrow;
      }
      throw Exception(
          'Connection failed. Please check your network and base URL.');
    }
  }

  /// Query {base}/models to fetch list of supported model IDs.
  Future<List<String>> listModels({
    required String apiKey,
    String baseUrl = kDefaultBaseUrl,
  }) async {
    final url = resolveUrl(baseUrl, '/models');
    final request = http.Request('GET', Uri.parse(url))
      ..headers.addAll({
        'Authorization': 'Bearer $apiKey',
      });

    try {
      final response =
          await _client.send(request).timeout(const Duration(seconds: 12));
      final responseBody = await response.stream.bytesToString();
      if (response.statusCode != 200) {
        throw Exception(formatHttpError(
            response.statusCode, responseBody, response.headers));
      }
      final json = jsonDecode(responseBody) as Map<String, dynamic>;
      final data = json['data'] as List<dynamic>?;
      if (data == null) return [];
      final models = <String>[];
      for (final item in data) {
        if (item is Map<String, dynamic> && item['id'] != null) {
          models.add(item['id'].toString());
        }
      }
      models.sort();
      return models;
    } on TimeoutException {
      throw Exception('Timeout fetching models list.');
    } catch (e) {
      if (e is Exception && e.toString().contains('Authentication')) rethrow;
      throw Exception('Failed to load models list from server.');
    }
  }

  /// Stream completion from {base}/chat/completions with real-time SSE parsing.
  ///
  /// If the endpoint rejects the request because of [extraFieldsJson], the call
  /// is retried once without it. Providers vary on what they accept here —
  /// Groq answers `400 property 'chat_template_kwargs' is unsupported` to the
  /// NVIDIA default — and the rejection always arrives on the status line,
  /// before any token is yielded, so the retry cannot duplicate output.
  Stream<StreamToken> streamChat({
    required String apiKey,
    required List<ChatMessage> messages,
    String baseUrl = kDefaultBaseUrl,
    String model = kDefaultModel,
    String systemPrompt = kDefaultSystemPrompt,
    double temperature = kDefaultTemperature,
    double topP = kDefaultTopP,
    int maxTokens = kDefaultMaxTokens,
    String extraFieldsJson = kDefaultExtraFields,
    int maxTurns = 8,
    void Function()? onExtrasRejected,
  }) async* {
    Future<http.StreamedResponse> send(String extras) {
      final url = resolveUrl(baseUrl, '/chat/completions');
      final body = buildRequestBody(
        model: model,
        messages: messages,
        systemPrompt: systemPrompt,
        temperature: temperature,
        topP: topP,
        maxTokens: maxTokens,
        stream: true,
        extraFieldsJson: extras,
        maxTurns: maxTurns,
      );
      final request = http.Request('POST', Uri.parse(url))
        ..headers.addAll({
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
        })
        ..body = jsonEncode(body);
      return _client.send(request);
    }

    final stopwatch = Stopwatch()..start();
    http.StreamedResponse response;
    try {
      response = await send(extraFieldsJson);
    } catch (e) {
      throw Exception(
          'Network connection error. Check your internet connection.');
    }

    // Retry once without the extra fields if they are what was refused. The
    // decision is made here, before a single token is yielded, so the retry
    // can never duplicate output.
    final refusedExtras =
        (response.statusCode == 400 || response.statusCode == 422) &&
            extraFieldsJson.trim().isNotEmpty;
    if (refusedExtras) {
      await response.stream.drain<void>();
      onExtrasRejected?.call();
      try {
        response = await send('');
      } catch (e) {
        throw Exception(
            'Network connection error. Check your internet connection.');
      }
    }

    if (response.statusCode != 200) {
      final errBody = await response.stream.bytesToString();
      throw Exception(
          formatHttpError(response.statusCode, errBody, response.headers));
    }

    var isFirst = true;
    var lineBuffer = '';

    await for (final chunk in response.stream.transform(utf8.decoder)) {
      lineBuffer += chunk;
      final lines = lineBuffer.split('\n');
      lineBuffer = lines.removeLast(); // Keep incomplete trailing fragment

      for (final rawLine in lines) {
        final line = rawLine.trim();
        if (!line.startsWith('data:')) continue;

        final dataStr = line.substring(5).trim();
        if (dataStr == '[DONE]') return;
        if (dataStr.isEmpty) continue;

        try {
          final json = jsonDecode(dataStr) as Map<String, dynamic>;
          final choices = json['choices'] as List<dynamic>?;
          if (choices == null || choices.isEmpty) continue;

          final delta = (choices[0] as Map<String, dynamic>)['delta']
              as Map<String, dynamic>?;
          if (delta == null) continue;

          // Check reasoning / thinking tokens
          final reasoningText = delta['reasoning'] as String? ??
              delta['reasoning_content'] as String?;
          if (reasoningText != null && reasoningText.isNotEmpty) {
            yield StreamToken(
              text: reasoningText,
              elapsed: stopwatch.elapsed,
              isFirstToken: isFirst,
              isReasoning: true,
            );
            isFirst = false;
            continue;
          }

          final content = delta['content'] as String?;
          if (content != null && content.isNotEmpty) {
            yield StreamToken(
              text: content,
              elapsed: stopwatch.elapsed,
              isFirstToken: isFirst,
              isReasoning: false,
            );
            isFirst = false;
          }
        } catch (_) {
          // Skip malformed individual SSE frames
        }
      }
    }
  }

  /// Run speed test benchmark for a candidate model.
  Future<SpeedTestResult> benchmarkModel({
    required String apiKey,
    required String modelId,
    String baseUrl = kDefaultBaseUrl,
    String prompt = 'Explain in two sentences why the sky is blue.',
    String extraFieldsJson = kDefaultExtraFields,
  }) async {
    final sw = Stopwatch()..start();
    Duration? ttft; // Time to first VISIBLE answer token
    Duration? ttfs; // Time to first complete sentence
    var tokenCount = 0;
    var visibleBuffer = '';
    var inReasoningTag = false;
    var streamedReasoning = false;
    var retriedWithoutExtra = false;

    Future<void> runAttempt(String extraJson) async {
      final messages = [ChatMessage(role: 'user', content: prompt)];
      await for (final token in streamChat(
        apiKey: apiKey,
        messages: messages,
        baseUrl: baseUrl,
        model: modelId,
        maxTokens: 256,
        extraFieldsJson: extraJson,
        // streamChat transparently drops the extras and retries when a model
        // refuses them; surface that so the results table can flag it.
        onExtrasRejected: () => retriedWithoutExtra = true,
      )) {
        tokenCount++;

        // Track reasoning flags
        if (token.isReasoning) {
          streamedReasoning = true;
          continue;
        }

        // Check embedded XML think tags: <think>...</think>
        final rawText = token.text;
        if (rawText.contains('<think>') ||
            rawText.contains('<thinking>') ||
            rawText.contains('<reasoning>')) {
          inReasoningTag = true;
          streamedReasoning = true;
        }

        if (inReasoningTag) {
          if (rawText.contains('</think>') ||
              rawText.contains('</thinking>') ||
              rawText.contains('</reasoning>')) {
            inReasoningTag = false;
          }
          continue;
        }

        // Visible token reached
        if (ttft == null && rawText.trim().isNotEmpty) {
          ttft = token.elapsed;
        }

        visibleBuffer += rawText;
        if (ttfs == null) {
          final clean = stripReasoning(visibleBuffer);
          if (findSentenceBoundary(clean) >= 0) {
            ttfs = token.elapsed;
          }
        }
      }
    }

    try {
      await runAttempt(extraFieldsJson);
    } catch (e) {
      // The extras-rejected retry already happened inside streamChat, so
      // anything surfacing here is a genuine failure.
      return SpeedTestResult(
        modelId: modelId,
        error: e.toString().replaceFirst('Exception: ', ''),
        retriedWithoutExtra: retriedWithoutExtra,
      );
    }

    sw.stop();
    final totalSec = sw.elapsed.inMicroseconds / 1e6;
    final tps = totalSec > 0 ? tokenCount / totalSec : 0.0;

    return SpeedTestResult(
      modelId: modelId,
      timeToFirstToken: ttft ?? sw.elapsed,
      timeToFirstSentence: ttfs ?? sw.elapsed,
      totalTime: sw.elapsed,
      tokenCount: tokenCount,
      tokensPerSecond: tps,
      thinksFirst: streamedReasoning,
      retriedWithoutExtra: retriedWithoutExtra,
    );
  }

  void dispose() {
    _client.close();
  }
}
