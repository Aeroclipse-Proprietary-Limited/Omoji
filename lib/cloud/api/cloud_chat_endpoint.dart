// Omoji file: lib/cloud/api/cloud_chat_endpoint.dart - cloud API integration
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:omoji/models/chat_message.dart';

typedef CloudChatJsonPoster = Future<dynamic> Function({
  required Uri endpoint,
  required String apiKey,
  required String providerName,
  required Map<String, Object?> body,
  String? apiKeyHeader,
});

abstract interface class CloudChatEndpoint {
  String get displayName;

  Future<String> send({
    required String apiKey,
    required List<ChatMessage> messages,
  });
}

class OpenAiCompatibleChatEndpoint implements CloudChatEndpoint {
  const OpenAiCompatibleChatEndpoint({
    required this.endpoint,
    required this.model,
    required this.displayName,
    this.jsonPoster,
  });

  final Uri endpoint;
  final String model;
  final CloudChatJsonPoster? jsonPoster;

  @override
  final String displayName;

  @override
  Future<String> send({
    required String apiKey,
    required List<ChatMessage> messages,
  }) async {
    final response = await (jsonPoster ?? _postJson)(
      endpoint: endpoint,
      apiKey: apiKey,
      providerName: displayName,
      body: {
        'model': model,
        'messages': [
          for (final message in messages)
            {
              'role': message.role == ChatRole.user ? 'user' : 'assistant',
              'content': message.text,
            },
        ],
        'stream': false,
        'max_tokens': 512,
      },
    );
    if (response is! Map ||
        response['choices'] is! List ||
        (response['choices'] as List).isEmpty) {
      throw FormatException('$displayName returned an empty response.');
    }

    final choice = (response['choices'] as List).first;
    final message = choice is Map ? choice['message'] : null;
    final content = message is Map ? message['content'] : null;
    return _requireText(content, displayName);
  }
}

class GoogleAiStudioChatEndpoint implements CloudChatEndpoint {
  const GoogleAiStudioChatEndpoint();

  static final _endpoint = Uri.https(
    'generativelanguage.googleapis.com',
    '/v1beta/models/google studio:generateContent',
  );

  @override
  String get displayName => 'Google AI Studio';

  @override
  Future<String> send({
    required String apiKey,
    required List<ChatMessage> messages,
  }) async {
    final response = await _postJson(
      endpoint: _endpoint,
      apiKey: apiKey,
      apiKeyHeader: 'x-goog-api-key',
      providerName: displayName,
      body: {
        'contents': [
          for (final message in messages)
            {
              'role': message.role == ChatRole.user ? 'user' : 'model',
              'parts': [
                {'text': message.text},
              ],
            },
        ],
        'generationConfig': {'maxOutputTokens': 512},
      },
    );
    final candidates = response is Map ? response['candidates'] : null;
    if (candidates is! List || candidates.isEmpty) {
      throw FormatException('$displayName returned an empty response.');
    }

    final candidate = candidates.first;
    final content = candidate is Map ? candidate['content'] : null;
    final parts = content is Map ? content['parts'] : null;
    final text = parts is List
        ? parts
              .whereType<Map>()
              .map((part) => part['text'])
              .whereType<String>()
              .join()
        : null;
    return _requireText(text, displayName);
  }
}

class CloudChatEndpointRegistry {
  const CloudChatEndpointRegistry._();

  static const supportedProviders = [
    'Gemini',
    'DeepSeek',
    'Requesty',
    'Xiaomi',
  ];

  static CloudChatEndpoint? create(
    String provider, {
    String requestyModel = 'google studio',
  }) {
    return switch (provider) {
      'Gemini' => const GoogleAiStudioChatEndpoint(),
      'DeepSeek' => OpenAiCompatibleChatEndpoint(
        endpoint: Uri(
          scheme: 'https',
          host: 'api.deepseek.com',
          path: '/chat/completions',
        ),
        model: 'deepseek-chat',
        displayName: 'DeepSeek',
      ),
      'Requesty' => OpenAiCompatibleChatEndpoint(
        endpoint: Uri(
          scheme: 'https',
          host: 'router.requesty.ai',
          path: '/v1/chat/completions',
        ),
        model: requestyModel,
        displayName: 'Requesty ($requestyModel)',
      ),
      'Xiaomi' => OpenAiCompatibleChatEndpoint(
        endpoint: Uri(
          scheme: 'https',
          host: 'zenmux.ai',
          path: '/api/v1/chat/completions',
        ),
        model: 'xiaomi/mimo-v2.6-flash',
        displayName: 'Xiaomi MiMo via ZenMux',
      ),
      _ => null,
    };
  }

  static String modelLabel(String provider, {String? requestyModel}) {
    return switch (provider) {
      'Gemini' => 'Google AI Studio',
      'DeepSeek' => 'DeepSeek Chat',
      'Requesty' => 'Requesty (${requestyModel ?? 'google studio'})',
      'Xiaomi' => 'Xiaomi MiMo via ZenMux',
      _ => provider,
    };
  }

  static String providerLabel(String provider) {
    return switch (provider) {
      'Gemini' => 'Google AI Studio',
      'DeepSeek' => 'DeepSeek Chat',
      'Requesty' => 'Requesty · choose model below',
      'Xiaomi' => 'Xiaomi MiMo via ZenMux',
      _ => provider,
    };
  }
}

Future<dynamic> _postJson({
  required Uri endpoint,
  required String apiKey,
  required String providerName,
  required Map<String, Object?> body,
  String? apiKeyHeader,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    return await _performJsonRequest(
      client,
      endpoint: endpoint,
      apiKey: apiKey,
      apiKeyHeader: apiKeyHeader,
      providerName: providerName,
      body: body,
    ).timeout(
      const Duration(seconds: 18),
      onTimeout: () {
        client.close(force: true);
        throw TimeoutException('The chat request took longer than 18 seconds.');
      },
    );
  } finally {
    client.close(force: true);
  }
}

Future<dynamic> _performJsonRequest(
  HttpClient client, {
  required Uri endpoint,
  required String apiKey,
  required String providerName,
  required Map<String, Object?> body,
  String? apiKeyHeader,
}) async {
  final request = await client.postUrl(endpoint);
  request.headers.contentType = ContentType.json;
  if (apiKeyHeader == null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
  } else {
    request.headers.set(apiKeyHeader, apiKey);
  }
  request.write(jsonEncode(body));

  final response = await request.close();
  final responseBody = await utf8.decodeStream(response);
  dynamic decoded;
  try {
    decoded = jsonDecode(responseBody);
  } on FormatException {
    decoded = null;
  }
  if (response.statusCode < 200 || response.statusCode >= 300) {
    final error = decoded is Map ? decoded['error'] : null;
    final errorMessage = error is Map ? error['message'] : null;
    final message = errorMessage is String
        ? errorMessage
        : 'HTTP ${response.statusCode}';
    throw HttpException('$providerName: $message');
  }
  return decoded;
}

String _requireText(Object? content, String providerName) {
  if (content is! String || content.trim().isEmpty) {
    throw FormatException('$providerName returned an empty response.');
  }
  return content.trim();
}
