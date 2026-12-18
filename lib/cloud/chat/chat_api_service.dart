// Omoji file: lib/cloud/chat/chat_api_service.dart - cloud API integration
import 'dart:async';
import 'dart:io';

import 'package:omoji/cloud/api/cloud_chat_endpoint.dart';
import 'package:omoji/ai/local/omoji_native_chat_endpoint.dart';
import 'package:omoji/models/chat_message.dart';
import 'package:omoji/configurations/app_settings.dart';

enum ChatApiValidationIssue {
  missingApiKey,
  geminiCooldown,
  cloudAttachmentsUnsupported,
  unsupportedCloudProvider,
  nativeEndpointUnavailable,
}

class ChatApiService {
  ChatApiService._({
    required this.superAgentsEnabled,
    required this.modelType,
    required this.cloudProvider,
    required this._apiKey,
    required this.requestyModel,
    required this._geminiCooldownUntilMs,
    required this._nativeEndpoint,
  }) : _cloudEndpoint = CloudChatEndpointRegistry.create(
         cloudProvider,
         requestyModel: requestyModel,
       );

  factory ChatApiService.fromSettings(
    Map<String, dynamic> settings, {
    OmojiNativeChatEndpoint nativeEndpoint = const OmojiNativeChatEndpoint(),
  }) {
    return ChatApiService._(
      superAgentsEnabled: settings['superAgentsEnabled'] as bool? ?? false,
      modelType: settings['superAgentModelType'] as String? ?? 'local',
      cloudProvider: _configuredProvider(settings),
      apiKey: _apiKeyForProvider(settings),
      requestyModel:
          settings['superAgentRequestyModel'] as String? ?? 'google studio',
      geminiCooldownUntilMs: settings['superAgentModelCooldownUntilMs'] as int?,
      nativeEndpoint: nativeEndpoint,
    );
  }

  factory ChatApiService.unconfigured() =>
      ChatApiService.fromSettings(const <String, dynamic>{});

  static Future<ChatApiService> load() async {
    return ChatApiService.fromSettings(await AppSettings.loadSettings());
  }

  final bool superAgentsEnabled;
  final String modelType;
  final String cloudProvider;
  final String requestyModel;
  final String _apiKey;
  final OmojiNativeChatEndpoint _nativeEndpoint;
  final CloudChatEndpoint? _cloudEndpoint;
  int? _geminiCooldownUntilMs;

  bool get isCloud => superAgentsEnabled && modelType == 'cloud';
  bool get nativeEndpointAvailable => _nativeEndpoint.isAvailable;
  String get providerDisplayName =>
      _cloudEndpoint?.displayName ?? cloudProvider;
  String get selectedModelName =>
      modelType == 'cloud' ? providerDisplayName : 'Local Omoji';
  String modelLabelForProvider(String provider) =>
      CloudChatEndpointRegistry.modelLabel(
        provider,
        requestyModel: requestyModel,
      );

  static String _configuredProvider(Map<String, dynamic> settings) {
    final provider = settings['superAgentCloudProvider'] as String?;
    return CloudChatEndpointRegistry.supportedProviders.contains(provider)
        ? provider!
        : CloudChatEndpointRegistry.supportedProviders.first;
  }

  static String _apiKeyForProvider(Map<String, dynamic> settings) {
    final provider = _configuredProvider(settings);
    final apiKeys = settings['superAgentApiKeys'];
    if (apiKeys is Map) {
      final key = apiKeys[provider];
      if (key is String) return key;
    }

    // Keep settings created before per-provider keys working for their
    // previously selected provider, without reusing that key for another API.
    final legacyProvider =
        settings['superAgentApiKeyProvider'] as String? ??
        settings['superAgentCloudProvider'] as String? ??
        'OpenAI';
    return legacyProvider == provider
        ? settings['superAgentApiKey'] as String? ?? ''
        : '';
  }

  ChatApiValidationIssue? validateRequest({required bool hasAttachments}) {
    if (isCloud) {
      if (_apiKey.isEmpty) return ChatApiValidationIssue.missingApiKey;
      if (_isGeminiCoolingDown) return ChatApiValidationIssue.geminiCooldown;
      if (hasAttachments) {
        return ChatApiValidationIssue.cloudAttachmentsUnsupported;
      }
      if (_cloudEndpoint == null) {
        return ChatApiValidationIssue.unsupportedCloudProvider;
      }
      return null;
    }
    if (!_nativeEndpoint.isAvailable) {
      return ChatApiValidationIssue.nativeEndpointUnavailable;
    }
    return null;
  }

  String validationMessage(ChatApiValidationIssue issue) {
    return switch (issue) {
      ChatApiValidationIssue.missingApiKey =>
        'I can’t reach my cloud chat yet because there’s no API key saved. Add your $providerDisplayName key in Settings, then try again.',
      ChatApiValidationIssue.geminiCooldown => 'Something doesnt seem right with Google. Your time is too precious so I stopped waiting for a responce, I recommend coming back after an hour',
      ChatApiValidationIssue.cloudAttachmentsUnsupported =>
        'Cloud text chat does not support attachments yet.',
      ChatApiValidationIssue.unsupportedCloudProvider => 'Google AI Studio, DeepSeek, Requesty, and Xiaomi chat are available so far.',
      ChatApiValidationIssue.nativeEndpointUnavailable => '',
    };
  }

  Future<String> sendMessage({
    required String prompt,
    required List<ChatMessage> messages,
    required List<QuantumAttachment> attachments,
  }) {
    if (isCloud) {
      final endpoint = _cloudEndpoint;
      if (endpoint == null) {
        throw StateError(
          'No cloud chat endpoint is configured for $cloudProvider.',
        );
      }
      return endpoint.send(apiKey: _apiKey, messages: messages);
    }
    return _nativeEndpoint.generateReply(
      prompt: prompt,
      attachments: attachments,
    );
  }

  bool shouldStartGeminiCooldown(Object error) {
    if (cloudProvider != 'Gemini') return false;
    final detail = error.toString().toLowerCase();
    return error is TimeoutException ||
        detail.contains('high demand') ||
        detail.contains('overloaded') ||
        detail.contains('503');
  }

  Future<void> startGeminiCooldown() async {
    _geminiCooldownUntilMs = DateTime.now()
        .add(const Duration(hours: 1))
        .millisecondsSinceEpoch;
    await AppSettings.saveSettings(
      superAgentModelOnCooldown: 'Google AI Studio',
      superAgentModelCooldownUntilMs: _geminiCooldownUntilMs,
    );
  }

  String friendlyError(Object error) {
    final provider = isCloud ? providerDisplayName : 'local chat';
    final detail = error.toString().toLowerCase();
    if (error is SocketException ||
        error is HandshakeException ||
        detail.contains('socketexception') ||
        detail.contains('failed host lookup')) {
      return 'I can’t reach $provider right now. Please check your internet connection and try again.';
    }
    if (shouldStartGeminiCooldown(error)) {
      return 'Something doesnt seem right with Google. Your time is too precious so I stopped waiting for a responce, I recommend coming back after an hour';
    }
    if (error is TimeoutException || detail.contains('timed out')) {
      return 'I’m taking too long to get a reply from $provider. I stopped waiting after 18 seconds; please try again.';
    }
    if (detail.contains('high demand') ||
        detail.contains('overloaded') ||
        detail.contains('503')) {
      return '$provider is busy right now because demand is high. Your key appears to be reaching the service; please try again in a little while.';
    }
    if (detail.contains('credit') ||
        detail.contains('balance') ||
        detail.contains('quota') ||
        detail.contains('insufficient')) {
      return 'I couldn’t answer because the $provider account appears to be out of credits or quota. Please check its balance, then try again.';
    }
    if (detail.contains('401') ||
        detail.contains('403') ||
        detail.contains('invalid api key') ||
        detail.contains('authentication')) {
      return 'I couldn’t sign in to $provider with the saved API key. Please check the key in Settings and try again.';
    }
    if (provider == 'Google AI Studio' &&
        (detail.contains('generativecontentrequest.model') ||
            detail.contains('generatecontentrequest.model') ||
            detail.contains('unexpected model name format'))) {
      return 'Google AI Studio couldn’t use the configured model. Please try a different provider in Settings.';
    }
    return 'I’m having trouble getting a reply from $provider right now. Please try again. (Details: ${error.toString().replaceFirst('Exception: ', '')})';
  }

  bool get _isGeminiCoolingDown =>
      cloudProvider == 'Gemini' &&
      _geminiCooldownUntilMs != null &&
      _geminiCooldownUntilMs! > DateTime.now().millisecondsSinceEpoch;
}
