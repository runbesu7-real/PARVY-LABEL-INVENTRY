import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/product_model.dart';
import 'catalog_matcher.dart';
import 'google_sheets_service.dart';
import 'sai_skills.dart';

class AiToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
  final dynamic result;
  final String status;
  final int executionMs;

  const AiToolCall({
    required this.id,
    required this.name,
    this.arguments = const {},
    this.result,
    this.status = 'completed',
    this.executionMs = 42,
  });

  Map<String, dynamic> toJson() {
    dynamic compactResult = result;
    if (result != null) {
      try {
        final encoded = jsonEncode(result);
        if (encoded.length > 600) {
          compactResult = {'summary': '${encoded.substring(0, 600)}...'};
        }
      } catch (_) {
        compactResult = null;
      }
    }
    return {
      'id': id,
      'name': name,
      'arguments': arguments,
      'result': compactResult,
      'status': status,
      'executionMs': executionMs,
    };
  }

  factory AiToolCall.fromJson(Map<String, dynamic> json) => AiToolCall(
        id: json['id'] as String? ?? 'tool_${DateTime.now().millisecondsSinceEpoch}',
        name: json['name'] as String? ?? 'tool',
        arguments: (json['arguments'] as Map<String, dynamic>?) ?? {},
        result: json['result'],
        status: json['status'] as String? ?? 'completed',
        executionMs: json['executionMs'] as int? ?? 42,
      );
}

class AiSource {
  final String title;
  final String type; // 'catalog', 'sheet', 'database', 'vision'
  final String reference;
  final String snippet;

  const AiSource({
    required this.title,
    required this.type,
    required this.reference,
    this.snippet = '',
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'type': type,
        'reference': reference,
        'snippet': snippet,
      };

  factory AiSource.fromJson(Map<String, dynamic> json) => AiSource(
        title: json['title'] as String? ?? 'Data Source',
        type: json['type'] as String? ?? 'sheet',
        reference: json['reference'] as String? ?? '',
        snippet: json['snippet'] as String? ?? '',
      );
}

class AiChatMessage {
  final String id;
  final String text;
  final bool isUser;
  final DateTime timestamp;
  final List<AiToolCall> toolCalls;
  final List<AiSource> sources;
  final Map<String, dynamic>? actionCard;
  final List<Map<String, dynamic>>? actionCards;
  final Uint8List? imageBytes;
  final bool isError;
  final bool isLocalFallback;
  final bool isVerified;
  final bool selfCorrected;
  final String? provider;

  AiChatMessage({
    required this.id,
    required this.text,
    required this.isUser,
    DateTime? timestamp,
    List<AiToolCall>? toolCalls,
    List<AiSource>? sources,
    this.actionCard,
    this.actionCards,
    this.imageBytes,
    this.isError = false,
    this.isLocalFallback = false,
    this.isVerified = false,
    this.selfCorrected = false,
    this.provider,
  })  : timestamp = timestamp ?? DateTime.now(),
        toolCalls = toolCalls ?? const [],
        sources = sources ?? const [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'isUser': isUser,
        'timestamp': timestamp.toIso8601String(),
        'toolCalls': toolCalls.map((t) => t.toJson()).toList(),
        'sources': sources.map((s) => s.toJson()).toList(),
        'actionCard': actionCard,
        'actionCards': actionCards,
        'isError': isError,
        'isLocalFallback': isLocalFallback,
        'isVerified': isVerified,
        'selfCorrected': selfCorrected,
        'provider': provider,
      };

  factory AiChatMessage.fromJson(Map<String, dynamic> json) {
    final parsedCalls = (json['toolCalls'] as List<dynamic>?)
        ?.map((e) => AiToolCall.fromJson(e as Map<String, dynamic>))
        .toList();
    final legacyTool = json['toolName'] as String?;
    final toolCalls = parsedCalls ??
        (legacyTool != null
            ? [
                AiToolCall(
                  id: 'call_${DateTime.now().millisecondsSinceEpoch}',
                  name: legacyTool,
                  arguments: (json['toolArgs'] as Map<String, dynamic>?) ?? const {},
                  result: json['toolResult'],
                  status: json['isError'] == true ? 'failed' : 'completed',
                ),
              ]
            : const <AiToolCall>[]);

    return AiChatMessage(
      id: json['id'] as String? ?? DateTime.now().millisecondsSinceEpoch.toString(),
      text: json['text'] as String? ?? '',
      isUser: json['isUser'] as bool? ?? false,
      timestamp: json['timestamp'] != null ? DateTime.tryParse(json['timestamp'] as String) : null,
      toolCalls: toolCalls,
      sources: (json['sources'] as List<dynamic>?)
          ?.map((e) => AiSource.fromJson(e as Map<String, dynamic>))
          .toList(),
      actionCard: json['actionCard'] as Map<String, dynamic>?,
      actionCards: (json['actionCards'] as List<dynamic>?)?.cast<Map<String, dynamic>>(),
      isError: json['isError'] as bool? ?? false,
      isLocalFallback: json['isLocalFallback'] as bool? ?? false,
      isVerified: json['isVerified'] as bool? ?? false,
      selfCorrected: json['selfCorrected'] as bool? ?? false,
      provider: json['provider'] as String?,
    );
  }
}

/// Persistent operational state for multi-turn conversation and slot merging.
class ConversationState {
  final String conversationId;
  String? activeIntent;
  String? pendingAction;
  String? productName;
  String? batchId;
  int? quantity;
  String? operatorNotes;
  String? awaitingField;
  bool awaitingConfirmation;
  String? idempotencyKey;
  DateTime lastUpdated;

  ConversationState({
    required this.conversationId,
    this.activeIntent,
    this.pendingAction,
    this.productName,
    this.batchId,
    this.quantity,
    this.operatorNotes,
    this.awaitingField,
    this.awaitingConfirmation = false,
    this.idempotencyKey,
    DateTime? lastUpdated,
  }) : lastUpdated = lastUpdated ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'conversation_id': conversationId,
        'active_intent': activeIntent,
        'pending_action': pendingAction,
        'product_name': productName,
        'batch_id': batchId,
        'quantity': quantity,
        'operator_notes': operatorNotes,
        'awaiting_field': awaitingField,
        'awaiting_confirmation': awaitingConfirmation,
        'idempotency_key': idempotencyKey,
        'last_updated': lastUpdated.toIso8601String(),
      };

  factory ConversationState.fromJson(Map<String, dynamic> json) => ConversationState(
        conversationId: json['conversation_id'] as String? ?? 'default',
        activeIntent: json['active_intent'] as String?,
        pendingAction: json['pending_action'] as String?,
        productName: json['product_name'] as String?,
        batchId: json['batch_id'] as String?,
        quantity: json['quantity'] as int?,
        operatorNotes: json['operator_notes'] as String?,
        awaitingField: json['awaiting_field'] as String?,
        awaitingConfirmation: json['awaiting_confirmation'] as bool? ?? false,
        idempotencyKey: json['idempotency_key'] as String?,
        lastUpdated: json['last_updated'] != null
            ? DateTime.tryParse(json['last_updated'] as String)
            : null,
      );

  void reset() {
    activeIntent = null;
    pendingAction = null;
    productName = null;
    batchId = null;
    quantity = null;
    operatorNotes = null;
    awaitingField = null;
    awaitingConfirmation = false;
    idempotencyKey = null;
    lastUpdated = DateTime.now();
  }
}

/// Normalized response from a single LLM provider round.
class _LlmTurnOutcome {
  final String text;
  final List<_RawToolInvocation> toolCalls;
  final Map<String, dynamic>? rawAssistantTurn;

  const _LlmTurnOutcome({
    required this.text,
    required this.toolCalls,
    this.rawAssistantTurn,
  });
}

class _RawToolInvocation {
  final String id;
  final String name;
  final Map<String, dynamic> arguments;

  const _RawToolInvocation({
    required this.id,
    required this.name,
    required this.arguments,
  });
}

/// Provider abstraction separating Gemini vs Groq wire formats from the shared tool loop.
abstract class _LlmProviderAdapter {
  String get providerId;
  String get criticModel;

  List<String> candidateModels({
    required bool hasImage,
    String? workingModel,
    String? modelOverride,
  });

  Uri endpointUri(String model);
  Map<String, String> headers();
  String encodeBody(Map<String, dynamic> body, String model) => jsonEncode(body);
  bool allowFallbackOn400(String? modelOverride) => modelOverride != null;

  List<Map<String, dynamic>> buildInitialMessages({
    required String systemInstruction,
    required List<Map<String, String>> historyTurns,
    required String userTurnText,
    Uint8List? imageBytes,
    required String mimeType,
  });

  Map<String, dynamic> buildRequestMap({
    required List<Map<String, dynamic>> messages,
    required String systemInstruction,
    required bool hasImage,
    required bool forceToolChoice,
    required String activeModel,
  });

  _LlmTurnOutcome? parseResponse(Map<String, dynamic> data);

  void appendToolRecoveryTurn(
    List<Map<String, dynamic>> messages,
    _LlmTurnOutcome outcome,
    String recoveryPrompt,
    String fallbackUserText,
  );

  void appendToolResults(
    List<Map<String, dynamic>> messages,
    _LlmTurnOutcome outcome,
    List<({String callId, String name, Map<String, dynamic> result})> results,
  );

  Map<String, dynamic> buildCriticRequest(
    String criticSystemPrompt,
    String criticUserPrompt,
  );

  String parseCriticJson(Map<String, dynamic> data);
}

class _GeminiAdapter extends _LlmProviderAdapter {
  final String Function() _apiKeyProvider;
  final String _defaultModel;
  final String _liteModel;

  _GeminiAdapter({
    required this._apiKeyProvider,
    required this._defaultModel,
    required this._liteModel,
  });

  @override
  String get providerId => AiAgentService.providerGemini;

  @override
  String get criticModel => _liteModel;

  @override
  List<String> candidateModels({
    required bool hasImage,
    String? workingModel,
    String? modelOverride,
  }) {
    if (modelOverride != null) {
      return <String>{modelOverride, 'gemini-3.6-flash', 'gemini-4-argon'}.toList();
    }
    return <String>{
      ?workingModel,
      _defaultModel,
      'gemini-3.6-flash',
      _liteModel,
      'gemini-flash-latest',
    }.toList();
  }

  @override
  Uri endpointUri(String model) => Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=${_apiKeyProvider()}',
      );

  @override
  Map<String, String> headers() => const {'Content-Type': 'application/json'};

  @override
  List<Map<String, dynamic>> buildInitialMessages({
    required String systemInstruction,
    required List<Map<String, String>> historyTurns,
    required String userTurnText,
    Uint8List? imageBytes,
    required String mimeType,
  }) {
    final contents = <Map<String, dynamic>>[
      for (final t in historyTurns)
        {
          'role': t['role'] == 'user' ? 'user' : 'model',
          'parts': [
            {'text': t['text']},
          ],
        },
    ];
    final userParts = <Map<String, dynamic>>[];
    if (imageBytes != null && imageBytes.isNotEmpty) {
      userParts.add({
        'inline_data': {
          'mime_type': mimeType,
          'data': base64Encode(imageBytes),
        },
      });
    }
    userParts.add({'text': userTurnText});
    contents.add({'role': 'user', 'parts': userParts});
    return contents;
  }

  @override
  Map<String, dynamic> buildRequestMap({
    required List<Map<String, dynamic>> messages,
    required String systemInstruction,
    required bool hasImage,
    required bool forceToolChoice,
    required String activeModel,
  }) {
    final map = <String, dynamic>{
      'contents': messages,
      'tools': [
        {'function_declarations': SaiSkills.toolDeclarations},
      ],
      'system_instruction': {
        'parts': [
          {'text': systemInstruction},
        ],
      },
      'generationConfig': {
        'thinkingConfig': {'thinkingLevel': hasImage ? 'MEDIUM' : 'LOW'},
        'maxOutputTokens': 2048,
      },
    };
    if (forceToolChoice) {
      map['tool_config'] = {
        'function_calling_config': {
          'mode': 'ANY',
          'allowed_function_names': ['prepare_batch_deductions', 'prepare_deduction'],
        },
      };
    }
    return map;
  }

  @override
  _LlmTurnOutcome? parseResponse(Map<String, dynamic> data) {
    final candidates = data['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) return null;
    final content = candidates[0]['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>?;
    if (parts == null || parts.isEmpty) return null;

    final buf = StringBuffer();
    final calls = <_RawToolInvocation>[];
    for (final part in parts) {
      if (part is! Map<String, dynamic>) continue;
      if (part.containsKey('text')) {
        buf.write(part['text']?.toString() ?? '');
      } else if (part.containsKey('functionCall')) {
        final fn = part['functionCall'] as Map<String, dynamic>;
        calls.add(_RawToolInvocation(
          id: 'gem_call_${calls.length}',
          name: fn['name']?.toString() ?? '',
          arguments: (fn['args'] as Map<String, dynamic>?) ?? const {},
        ));
      }
    }
    return _LlmTurnOutcome(
      text: buf.toString(),
      toolCalls: calls,
      rawAssistantTurn: {'role': 'model', 'parts': parts},
    );
  }

  @override
  void appendToolRecoveryTurn(
    List<Map<String, dynamic>> messages,
    _LlmTurnOutcome outcome,
    String recoveryPrompt,
    String fallbackUserText,
  ) {
    if (outcome.rawAssistantTurn != null) {
      messages.add(outcome.rawAssistantTurn!);
    }
    messages.add({
      'role': 'user',
      'parts': [
        {'text': recoveryPrompt},
      ],
    });
  }

  @override
  void appendToolResults(
    List<Map<String, dynamic>> messages,
    _LlmTurnOutcome outcome,
    List<({String callId, String name, Map<String, dynamic> result})> results,
  ) {
    if (outcome.rawAssistantTurn != null) {
      messages.add(outcome.rawAssistantTurn!);
    }
    messages.add({
      'role': 'user',
      'parts': [
        for (final r in results)
          {
            'functionResponse': {
              'name': r.name,
              'response': {'result': r.result},
            },
          },
      ],
    });
  }

  @override
  Map<String, dynamic> buildCriticRequest(
    String criticSystemPrompt,
    String criticUserPrompt,
  ) =>
      {
        'system_instruction': {
          'parts': [
            {'text': criticSystemPrompt},
          ],
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': criticUserPrompt},
            ],
          },
        ],
        'generationConfig': {
          'thinkingConfig': {'thinkingLevel': 'LOW'},
          'maxOutputTokens': 512,
          'responseMimeType': 'application/json',
          'responseSchema': {
            'type': 'OBJECT',
            'properties': {
              'is_accurate': {'type': 'BOOLEAN'},
              'issues': {
                'type': 'ARRAY',
                'items': {'type': 'STRING'},
              },
              'corrected_reply': {'type': 'STRING'},
            },
            'required': ['is_accurate'],
          },
        },
      };

  @override
  String parseCriticJson(Map<String, dynamic> data) {
    final parts = data['candidates']?[0]?['content']?['parts'] as List?;
    return parts != null && parts.isNotEmpty ? (parts[0]['text']?.toString() ?? '') : '';
  }
}

class _GroqAdapter extends _LlmProviderAdapter {
  final String Function() _apiKeyProvider;
  final String _defaultModel;
  final String _criticModel;
  final Set<String> _visionModels;

  _GroqAdapter({
    required this._apiKeyProvider,
    required this._defaultModel,
    required this._criticModel,
    required this._visionModels,
  });

  @override
  String get providerId => AiAgentService.providerGroq;

  @override
  String get criticModel => _criticModel;

  @override
  List<String> candidateModels({
    required bool hasImage,
    String? workingModel,
    String? modelOverride,
  }) {
    if (modelOverride != null) {
      return <String>{modelOverride, _criticModel, 'llama-3.3-70b-versatile'}.toList();
    }
    if (hasImage) {
      return <String>{..._visionModels}.toList();
    }
    return <String>{
      ?workingModel,
      _defaultModel,
      'llama-3.3-70b-versatile',
      'qwen/qwen3-32b',
      _criticModel,
    }.toList();
  }

  @override
  Uri endpointUri(String model) =>
      Uri.parse('https://api.groq.com/openai/v1/chat/completions');

  @override
  Map<String, String> headers() => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${_apiKeyProvider()}',
      };

  @override
  String encodeBody(Map<String, dynamic> body, String model) =>
      jsonEncode({...body, 'model': model});

  @override
  bool allowFallbackOn400(String? modelOverride) => true;

  @override
  List<Map<String, dynamic>> buildInitialMessages({
    required String systemInstruction,
    required List<Map<String, String>> historyTurns,
    required String userTurnText,
    Uint8List? imageBytes,
    required String mimeType,
  }) {
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemInstruction},
      for (final t in historyTurns) {'role': t['role']!, 'content': t['text']!},
    ];
    if (imageBytes != null && imageBytes.isNotEmpty) {
      messages.add({
        'role': 'user',
        'content': [
          {'type': 'text', 'text': userTurnText},
          {
            'type': 'image_url',
            'image_url': {'url': 'data:$mimeType;base64,${base64Encode(imageBytes)}'},
          },
        ],
      });
    } else {
      messages.add({'role': 'user', 'content': userTurnText});
    }
    return messages;
  }

  @override
  Map<String, dynamic> buildRequestMap({
    required List<Map<String, dynamic>> messages,
    required String systemInstruction,
    required bool hasImage,
    required bool forceToolChoice,
    required String activeModel,
  }) =>
      {
        'model': activeModel,
        'messages': messages,
        'tools': SaiSkills.openAiTools,
        'tool_choice': forceToolChoice ? 'required' : 'auto',
        'max_tokens': 2048,
      };

  @override
  _LlmTurnOutcome? parseResponse(Map<String, dynamic> data) {
    final choices = data['choices'] as List<dynamic>?;
    if (choices == null || choices.isEmpty) return null;
    final messageObj = choices[0]['message'] as Map<String, dynamic>?;
    if (messageObj == null) return null;

    final cleanedText = AiAgentService.stripThinkTags(
      messageObj['content']?.toString() ?? '',
    );
    final rawTools = messageObj['tool_calls'] as List<dynamic>? ?? const [];
    final calls = <_RawToolInvocation>[];
    for (var i = 0; i < rawTools.length; i++) {
      final tc = rawTools[i];
      if (tc is! Map<String, dynamic>) continue;
      final fn = (tc['function'] as Map<String, dynamic>?) ?? const {};
      final rawArgs = fn['arguments'];
      Map<String, dynamic> args = {};
      if (rawArgs is String && rawArgs.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(rawArgs);
          if (decoded is Map<String, dynamic>) args = decoded;
        } catch (e) {
          debugPrint('Malformed Groq tool arguments ignored: $e');
        }
      } else if (rawArgs is Map<String, dynamic>) {
        args = rawArgs;
      }
      calls.add(_RawToolInvocation(
        id: tc['id']?.toString() ?? 'groq_call_$i',
        name: fn['name']?.toString() ?? '',
        arguments: args,
      ));
    }

    return _LlmTurnOutcome(
      text: cleanedText,
      toolCalls: calls,
      rawAssistantTurn: messageObj,
    );
  }

  @override
  void appendToolRecoveryTurn(
    List<Map<String, dynamic>> messages,
    _LlmTurnOutcome outcome,
    String recoveryPrompt,
    String fallbackUserText,
  ) {
    for (final m in messages) {
      if (m['content'] is List) {
        m['content'] = fallbackUserText;
      }
    }
    messages.add({'role': 'assistant', 'content': outcome.text});
    messages.add({'role': 'user', 'content': recoveryPrompt});
  }

  @override
  void appendToolResults(
    List<Map<String, dynamic>> messages,
    _LlmTurnOutcome outcome,
    List<({String callId, String name, Map<String, dynamic> result})> results,
  ) {
    if (outcome.rawAssistantTurn != null) {
      messages.add(outcome.rawAssistantTurn!);
    }
    for (final r in results) {
      messages.add({
        'role': 'tool',
        'tool_call_id': r.callId,
        'content': jsonEncode(r.result),
      });
    }
  }

  @override
  Map<String, dynamic> buildCriticRequest(
    String criticSystemPrompt,
    String criticUserPrompt,
  ) =>
      {
        'model': _criticModel,
        'messages': [
          {'role': 'system', 'content': criticSystemPrompt},
          {'role': 'user', 'content': criticUserPrompt},
        ],
        'response_format': {'type': 'json_object'},
        'max_tokens': 512,
      };

  @override
  String parseCriticJson(Map<String, dynamic> data) => AiAgentService.stripThinkTags(
        data['choices']?[0]?['message']?['content']?.toString() ?? '',
      );
}

class AiAgentService {
  static final AiAgentService _instance = AiAgentService._internal();
  factory AiAgentService() => _instance;
  AiAgentService._internal();

  static const String providerGemini = 'gemini';
  static const String providerGroq = 'groq';

  static const String _prefKeyActiveProvider = 'sai_ai_provider';
  static const String _prefKeyGeminiKey = 'gemini_api_key';
  static const String _prefKeyWorkingModel = 'sai_working_gemini_model';
  static const String _prefKeyGroqKey = 'groq_api_key';
  static const String _prefKeyWorkingGroqModel = 'sai_working_groq_model';
  static const String _prefKeyChatHistory = 'sai_chat_history_v2';
  static const String _prefKeyUserMemories = 'sai_user_memories_v2';
  static const String _prefKeyEpisodicMemories = 'sai_episodic_memories_v1';
  static const String _prefKeyConversationState = 'sai_conversation_state_v2';

  static const String _defaultApiKey = String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');
  static const String _defaultGroqApiKey = String.fromEnvironment('GROQ_API_KEY', defaultValue: '');
  static const String _defaultModel = 'gemini-4-argon';
  static const String _fastLiteModel = 'gemini-3.5-flash-lite';
  static const String _defaultGroqModel = 'openai/gpt-oss-120b';
  static const String _fastGroqCriticModel = 'llama-3.1-8b-instant';

  static const Set<String> groqVisionModels = {
    'meta-llama/llama-4-scout-17b-16e-instruct',
    'qwen/qwen3.8-27b',
  };

  SharedPreferences? _prefsInstance;
  Future<SharedPreferences> get _prefs async =>
      _prefsInstance ??= await SharedPreferences.getInstance();

  final http.Client _httpClient = http.Client();
  final ValueNotifier<int> settingsVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> historyVersion = ValueNotifier<int>(0);

  String _activeProvider = providerGemini;
  String _apiKey = _defaultApiKey;
  String? _workingModel;
  String _groqApiKey = _defaultGroqApiKey;
  String? _workingGroqModel;
  String? _lastApiError;
  Future<void>? _initFuture;

  final List<AiChatMessage> _messages = [];
  List<AiChatMessage> get messages => List.unmodifiable(_messages);

  final Map<String, Map<String, dynamic>> _userMemories = {};
  final List<Map<String, dynamic>> _episodicMemories = [];
  ConversationState conversationState = ConversationState(conversationId: 'default');

  late final _GeminiAdapter _geminiAdapter = _GeminiAdapter(
    apiKeyProvider: () => _apiKey,
    defaultModel: _defaultModel,
    liteModel: _fastLiteModel,
  );
  late final _GroqAdapter _groqAdapter = _GroqAdapter(
    apiKeyProvider: () => _groqApiKey,
    defaultModel: _defaultGroqModel,
    criticModel: _fastGroqCriticModel,
    visionModels: groqVisionModels,
  );

  _LlmProviderAdapter get _activeAdapter => isGroqActive ? _groqAdapter : _geminiAdapter;

  String get activeProvider => _activeProvider;
  bool get isGroqActive => _activeProvider == providerGroq;
  String get activeProviderLabel => isGroqActive ? 'Groq' : 'Gemini';
  String get apiKey => _apiKey;
  String get groqApiKey => _groqApiKey;
  String get model => _workingModel ?? _defaultModel;
  String get groqModel => _workingGroqModel ?? _defaultGroqModel;
  String get activeModel => isGroqActive ? groqModel : model;
  bool get hasGeminiKey => _apiKey.trim().isNotEmpty;
  bool get hasGroqKey => _groqApiKey.trim().isNotEmpty;
  bool get hasApiKey => isGroqActive ? hasGroqKey : hasGeminiKey;

  static String stripThinkTags(String text) => text
      .replaceAll(RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false), '')
      .trim();

  // -------------------------------------------------------------
  // Initialization & Memory Persistence
  // -------------------------------------------------------------

  Future<void> init() => _initFuture ??= _performInit();

  Future<void> _performInit() async {
    try {
      final p = await _prefs;

      final savedProvider = p.getString(_prefKeyActiveProvider);
      if (savedProvider == providerGroq || savedProvider == providerGemini) {
        _activeProvider = savedProvider!;
      }

      final savedKey = p.getString(_prefKeyGeminiKey);
      if (savedKey != null && savedKey.isNotEmpty) _apiKey = savedKey;

      final savedGroqKey = p.getString(_prefKeyGroqKey);
      if (savedGroqKey != null && savedGroqKey.isNotEmpty) _groqApiKey = savedGroqKey;

      final savedWorkingGroqModel = p.getString(_prefKeyWorkingGroqModel);
      if (savedWorkingGroqModel != null &&
          savedWorkingGroqModel.isNotEmpty &&
          !groqVisionModels.contains(savedWorkingGroqModel)) {
        _workingGroqModel = savedWorkingGroqModel;
      } else if (savedWorkingGroqModel != null) {
        await p.remove(_prefKeyWorkingGroqModel);
      }

      final savedWorkingModel = p.getString(_prefKeyWorkingModel);
      if (savedWorkingModel != null &&
          savedWorkingModel.isNotEmpty &&
          !savedWorkingModel.contains('1.5') &&
          !savedWorkingModel.contains('2.0') &&
          savedWorkingModel != 'gemini-3.8-flash' &&
          savedWorkingModel != 'gemini-3.7-flash' &&
          savedWorkingModel != 'gemini-3.5-flash' &&
          savedWorkingModel != 'gemini-4-hydrogen') {
        _workingModel = savedWorkingModel;
      } else if (savedWorkingModel != null) {
        await p.remove(_prefKeyWorkingModel);
      }

      final savedHistory = p.getString(_prefKeyChatHistory);
      if (savedHistory != null && savedHistory.isNotEmpty) {
        try {
          final decoded = jsonDecode(savedHistory) as List<dynamic>;
          _messages
            ..clear()
            ..addAll(
              decoded.whereType<Map<String, dynamic>>().map(AiChatMessage.fromJson),
            );
        } catch (e) {
          debugPrint('Failed to decode chat history: $e');
        }
      }

      final savedMemories = p.getString(_prefKeyUserMemories);
      if (savedMemories != null && savedMemories.isNotEmpty) {
        try {
          final decoded = jsonDecode(savedMemories) as Map<String, dynamic>;
          _userMemories.clear();
          decoded.forEach((k, v) {
            if (v is Map<String, dynamic>) _userMemories[k] = v;
          });
        } catch (e) {
          debugPrint('Failed to decode user memories: $e');
        }
      }

      final savedEpisodes = p.getString(_prefKeyEpisodicMemories);
      if (savedEpisodes != null && savedEpisodes.isNotEmpty) {
        try {
          final decoded = jsonDecode(savedEpisodes) as List<dynamic>;
          _episodicMemories
            ..clear()
            ..addAll(decoded.whereType<Map<String, dynamic>>());
        } catch (e) {
          debugPrint('Failed to decode episodic memories: $e');
        }
      }

      final savedState = p.getString(_prefKeyConversationState);
      if (savedState != null && savedState.isNotEmpty) {
        try {
          conversationState =
              ConversationState.fromJson(jsonDecode(savedState) as Map<String, dynamic>);
        } catch (e) {
          debugPrint('Failed to decode conversation state: $e');
        }
      }
    } catch (e) {
      debugPrint('AiAgentService init error: $e');
    }
    settingsVersion.value++;
    historyVersion.value++;
  }

  Future<void> _saveChatHistory() async {
    try {
      final p = await _prefs;
      final toSave =
          _messages.length > 30 ? _messages.sublist(_messages.length - 30) : _messages;
      await p.setString(
        _prefKeyChatHistory,
        jsonEncode(toSave.map((m) => m.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('Failed to save chat history: $e');
    }
  }

  Future<void> _saveUserMemories() async {
    try {
      final p = await _prefs;
      await p.setString(_prefKeyUserMemories, jsonEncode(_userMemories));
    } catch (e) {
      debugPrint('Failed to save user memories: $e');
    }
  }

  Future<void> _saveConversationState() async {
    try {
      final p = await _prefs;
      conversationState.lastUpdated = DateTime.now();
      await p.setString(_prefKeyConversationState, jsonEncode(conversationState.toJson()));
    } catch (e) {
      debugPrint('Failed to save conversation state: $e');
    }
  }

  // -------------------------------------------------------------
  // Memory & Provider Settings API
  // -------------------------------------------------------------

  List<Map<String, dynamic>> getMemories() => _userMemories.values.toList();

  Future<void> recordEpisode(String type, String summary) async {
    await init();
    final cleanSummary = summary.trim();
    if (cleanSummary.isEmpty) return;
    _episodicMemories.insert(0, {
      'type': type,
      'summary': cleanSummary,
      'timestamp': DateTime.now().toIso8601String(),
    });
    if (_episodicMemories.length > 40) {
      _episodicMemories.removeRange(40, _episodicMemories.length);
    }
    try {
      final p = await _prefs;
      await p.setString(_prefKeyEpisodicMemories, jsonEncode(_episodicMemories));
    } catch (e) {
      debugPrint('Failed to save episodic memories: $e');
    }
  }

  Future<void> saveMemory(String key, String value, [String category = 'preference']) async {
    await init();
    final cleanKey = key.trim().toLowerCase();
    final cleanVal = value.trim();
    if (cleanKey.isEmpty || cleanVal.isEmpty) return;

    _userMemories[cleanKey] = {
      'key': cleanKey,
      'value': cleanVal,
      'category': category,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    await _saveUserMemories();
  }

  Future<bool> deleteMemory(String key) async {
    await init();
    final cleanKey = key.trim().toLowerCase();
    if (!_userMemories.containsKey(cleanKey)) return false;
    _userMemories.remove(cleanKey);
    await _saveUserMemories();
    return true;
  }

  void clearOperationalMemory() {
    conversationState.reset();
    _saveConversationState();
  }

  Future<void> saveProviderSettings({
    required String provider,
    required String geminiApiKey,
    required String groqApiKey,
  }) async {
    await init();
    _activeProvider =
        provider.trim().toLowerCase() == providerGroq ? providerGroq : providerGemini;
    _apiKey = geminiApiKey.trim();
    _groqApiKey = groqApiKey.trim();
    _lastApiError = null;
    settingsVersion.value++;
    try {
      final p = await _prefs;
      await p.setString(_prefKeyActiveProvider, _activeProvider);
      await p.setString(_prefKeyGeminiKey, _apiKey);
      await p.setString(_prefKeyGroqKey, _groqApiKey);
    } catch (e) {
      debugPrint('Failed to persist provider settings: $e');
    }
  }

  Future<void> saveProvider(String provider) => saveProviderSettings(
        provider: provider,
        geminiApiKey: _apiKey,
        groqApiKey: _groqApiKey,
      );

  void addMessage(AiChatMessage message) {
    _messages.add(message);
    historyVersion.value++;
    _saveChatHistory();
  }

  Future<void> persistHistory() => _saveChatHistory();

  Future<void> clearHistory() async {
    await init();
    _messages.clear();
    clearOperationalMemory();
    historyVersion.value++;
    try {
      final p = await _prefs;
      await p.remove(_prefKeyChatHistory);
    } catch (e) {
      debugPrint('Failed to clear chat history: $e');
    }
  }

  // -------------------------------------------------------------
  // Deduction Preparation, Validation & Execution
  // -------------------------------------------------------------

  ProductItem? findMatchingProduct(String rawQuery) =>
      CatalogMatcher.findBestMatch(GoogleSheetsService().cachedProducts, rawQuery);

  Map<String, dynamic> prepareDeduction({
    required String productName,
    required String batchId,
    required int quantity,
    String notes = '',
    bool updateState = true,
  }) {
    final cleanBatch = batchId.trim().toUpperCase().replaceAll(
          RegExp(r'^(?:BATCH|LOT|ID)\s*[:#\-]?\s*', caseSensitive: false),
          '',
        );
    if (cleanBatch.isEmpty) {
      return {
        'readyToLog': false,
        'error': 'Batch ID is required.',
        'productName': productName,
        'batchId': '',
        'quantityDeducted': quantity,
        'notes': notes.trim(),
      };
    }

    if (quantity <= 0) {
      return {
        'readyToLog': false,
        'error': 'Invalid quantity ($quantity). Must be greater than zero.',
        'productName': productName,
        'batchId': cleanBatch,
        'quantityDeducted': quantity,
        'notes': notes.trim(),
      };
    }

    var matched = findMatchingProduct(productName);
    if (matched == null) {
      final prefixM = RegExp(r'^([A-Za-z0-9]{2,5})\s*[-–/]').firstMatch(cleanBatch);
      if (prefixM != null) {
        matched = findMatchingProduct('${prefixM.group(1)} $productName');
      }
    }

    if (matched == null) {
      return {
        'readyToLog': false,
        'error': 'Unrecognized product "$productName". Not found in registered catalog SKUs.',
        'productName': productName,
        'batchId': cleanBatch,
        'quantityDeducted': quantity,
        'notes': notes.trim(),
      };
    }

    final currentAvailable = matched.currentStock;
    if (quantity > currentAvailable) {
      return {
        'readyToLog': false,
        'error':
            'Insufficient stock: requested $quantity, only $currentAvailable available for ${matched.productName}.',
        'productName': matched.productName,
        'batchId': cleanBatch,
        'quantityDeducted': quantity,
        'currentStock': currentAvailable,
        'notes': notes.trim(),
      };
    }

    final card = <String, dynamic>{
      'readyToLog': true,
      'productName': matched.productName,
      'batchId': cleanBatch,
      'quantityDeducted': quantity,
      'currentStock': currentAvailable,
      'notes': notes.trim(),
      'idempotencyKey': 'idemp_${DateTime.now().millisecondsSinceEpoch}',
    };

    if (updateState) {
      conversationState.productName = matched.productName;
      conversationState.batchId = cleanBatch;
      conversationState.quantity = quantity;
      conversationState.operatorNotes = notes;
      conversationState.idempotencyKey = card['idempotencyKey'] as String;
      _saveConversationState();
    }

    return card;
  }

  Map<String, dynamic> prepareBatchDeductions(List<dynamic> items) {
    final List<Map<String, dynamic>> preparedList = [];
    final Map<String, int> runningStock = {};
    int validCount = 0;
    int flaggedCount = 0;

    for (var i = 0; i < items.length; i++) {
      final raw = items[i];
      if (raw is! Map) continue;

      final prodName = raw['product_name']?.toString().trim() ?? '';
      final batch = raw['batch_id']?.toString().trim() ?? '';
      final qty = int.tryParse(raw['quantity']?.toString() ?? '') ?? 0;
      final notes = raw['notes']?.toString().trim() ?? '';

      final prep = prepareDeduction(
        productName: prodName.isNotEmpty ? prodName : 'Unknown Product',
        batchId: batch,
        quantity: qty,
        notes: notes,
        updateState: false,
      );

      if (prep['readyToLog'] == true) {
        final officialName = prep['productName'] as String;
        final avail = runningStock[officialName] ?? (prep['currentStock'] as int);
        if (qty > avail) {
          prep['readyToLog'] = false;
          prep['currentStock'] = avail;
          prep['error'] =
              'Insufficient stock in slip sequence: requested $qty, only $avail left for $officialName.';
          flaggedCount++;
        } else {
          prep['currentStock'] = avail;
          runningStock[officialName] = avail - qty;
          validCount++;
        }
      } else {
        flaggedCount++;
      }

      prep['seqOrder'] = i + 1;
      preparedList.add(prep);
    }

    return {
      'readyToLogBatch': preparedList.isNotEmpty,
      'items': preparedList,
      'count': preparedList.length,
      'validCount': validCount,
      'flaggedCount': flaggedCount,
    };
  }

  /// Validates an edited deduction card against current stock minus pending sibling cards.
  Map<String, dynamic> validateEditedCard({
    required String productName,
    required String batchId,
    required int quantity,
    String notes = '',
    Map<String, dynamic>? editingCard,
    List<Map<String, dynamic>>? batchCards,
  }) {
    final prep = prepareDeduction(
      productName: productName.trim(),
      batchId: batchId.trim(),
      quantity: quantity,
      notes: notes.trim(),
      updateState: false,
    );

    if (prep['readyToLog'] == true && batchCards != null) {
      final targetSku = prep['productName']?.toString() ?? '';
      int reservedByOthers = 0;
      for (final other in batchCards) {
        if (identical(other, editingCard)) continue;
        if (other['isConfirmed'] != true &&
            other['readyToLog'] == true &&
            other['productName'] == targetSku) {
          reservedByOthers +=
              int.tryParse(other['quantityDeducted']?.toString() ?? '0') ?? 0;
        }
      }
      final avail = (prep['currentStock'] as int? ?? 0) - reservedByOthers;
      if (quantity > avail) {
        return {
          'readyToLog': false,
          'error':
              'Insufficient stock after pending slip rows: requested $quantity, only $avail left for $targetSku.',
        };
      }
      prep['currentStock'] = avail;
    }
    return prep;
  }

  /// Commits a single prepared deduction card through GoogleSheetsService and logs chat/episodes.
  Future<Map<String, dynamic>> commitPreparedDeduction(Map<String, dynamic> card) async {
    await init();
    final productName = card['productName']?.toString() ?? '';
    final batchId = card['batchId']?.toString() ?? '';
    final qty = int.tryParse(card['quantityDeducted']?.toString() ?? '0') ?? 0;
    final notes = card['notes']?.toString() ?? '';
    final idemp = card['idempotencyKey']?.toString() ?? '';

    final result = await GoogleSheetsService().recordDeduction(
      batchId: batchId,
      productName: productName,
      quantityDeducted: qty,
      operatorNotes: notes,
      idempotencyKey: idemp,
    );

    if (result['success'] == true) {
      card['isConfirmed'] = true;
      await recordEpisode(
        'deduction',
        'Deducted $qty labels from batch $batchId for $productName.',
      );
      final isSynced = result['synced'] == true;
      final syncNote = isSynced
          ? 'Synced directly to cloud ledger (Date & Balance auto-updated by Sheet)'
          : 'Stored in offline queue (ready to sync)';

      addMessage(
        AiChatMessage(
          id: 'conf_${DateTime.now().millisecondsSinceEpoch}',
          text:
              'Done — $qty labels deducted from batch $batchId for **$productName**.\n\n'
              '• **Status**: $syncNote',
          isUser: false,
          sources: const [
            AiSource(
              title: 'Batch Deduction Log',
              type: 'sheet',
              reference: 'Google Sheet: Batch Deduction Log',
              snippet: 'Appended deduction record with verified batch and quantity.',
            ),
            AiSource(
              title: 'Label Inventory Tracker',
              type: 'catalog',
              reference: 'Google Sheet: Label Inventory Tracker',
              snippet: 'Verified running SKU stock balance.',
            ),
          ],
        ),
      );
    }
    return result;
  }

  /// Commits all ready unconfirmed cards in a scanned slip batch.
  Future<({int successCount, int syncedCount, int flaggedCount, List<String> failedSummary})>
      commitBatchDeductions(List<Map<String, dynamic>> cards) async {
    await init();
    final unconfirmed = cards
        .where((c) => c['isConfirmed'] != true && c['readyToLog'] != false)
        .toList();
    final flaggedCount = cards.where((c) => c['readyToLog'] == false).length;

    int successCount = 0;
    int syncedCount = 0;
    final confirmedSummary = <String>[];
    final failedSummary = <String>[];

    for (final card in unconfirmed) {
      final productName = card['productName']?.toString() ?? '';
      final batchId = card['batchId']?.toString() ?? '';
      final qty = int.tryParse(card['quantityDeducted']?.toString() ?? '0') ?? 0;
      final notes = card['notes']?.toString() ?? '';
      final idemp = card['idempotencyKey']?.toString() ?? '';

      try {
        final result = await GoogleSheetsService().recordDeduction(
          batchId: batchId,
          productName: productName,
          quantityDeducted: qty,
          operatorNotes: notes,
          idempotencyKey: idemp,
        );
        if (result['success'] == true) {
          successCount++;
          if (result['synced'] == true) syncedCount++;
          card['isConfirmed'] = true;
          confirmedSummary.add('• **$productName** (`$batchId`): -$qty units');
        } else {
          final err = result['message']?.toString() ?? 'Validation failed';
          card['error'] = err;
          card['readyToLog'] = false;
          failedSummary.add('• **$productName** (`$batchId`): $err');
        }
      } catch (e) {
        failedSummary.add('• **$productName** (`$batchId`): $e');
      }
    }

    if (successCount > 0) {
      await recordEpisode(
        'batch_deduction',
        'Confirmed $successCount batch deduction(s) ($syncedCount synced, ${flaggedCount + failedSummary.length} flagged/failed).',
      );
      final allSynced = syncedCount == successCount;
      final skippedNote = (flaggedCount > 0 || failedSummary.isNotEmpty)
          ? '\n\n⚠️ **Needs Review**: ${flaggedCount + failedSummary.length} item(s) were not deducted and require manual verification.'
          : '';
      addMessage(
        AiChatMessage(
          id: 'batch_conf_${DateTime.now().millisecondsSinceEpoch}',
          text:
              '✅ **Batch Deductions Confirmed ($successCount items)!**\n\n'
              '${confirmedSummary.join('\n')}\n\n'
              '• **Sync Status**: ${allSynced ? 'Synced directly to Google Sheets.' : 'Google Sheet not connected — saved offline only.'}$skippedNote',
          isUser: false,
          sources: const [
            AiSource(
              title: 'Multimodal Vision OCR',
              type: 'vision',
              reference: 'Paper Slip / Screenshot OCR',
              snippet: 'Extracted multiple row deductions with batch numbers and quantities.',
            ),
            AiSource(
              title: 'Batch Deduction Log',
              type: 'sheet',
              reference: 'Google Sheet: Batch Deduction Log',
              snippet: 'Appended batch entries to cloud ledger.',
            ),
          ],
        ),
      );
    } else {
      await persistHistory();
    }

    return (
      successCount: successCount,
      syncedCount: syncedCount,
      flaggedCount: flaggedCount,
      failedSummary: failedSummary,
    );
  }

  // -------------------------------------------------------------
  // Tool Dispatcher
  // -------------------------------------------------------------

  Map<String, dynamic> executeTool(String toolName, Map<String, dynamic> args) {
    switch (toolName) {
      case 'search_catalog':
        return SaiSkills.searchCatalog(
          query: args['query']?.toString() ?? '',
          statusFilter: args['status_filter']?.toString() ?? '',
          limit: int.tryParse(args['limit']?.toString() ?? '') ?? 10,
        );
      case 'check_stock':
        return SaiSkills.checkStock(args['sku_query']?.toString() ?? '');
      case 'analyze_inventory':
        return SaiSkills.analyzeInventory(args['focus']?.toString());
      case 'list_critical_shortages':
        return SaiSkills.listCriticalShortages(args['status_filter']?.toString());
      case 'get_recent_deductions':
        return SaiSkills.getRecentDeductions(
          productQuery: args['product_query']?.toString() ?? '',
          batchId: args['batch_id']?.toString() ?? '',
          limit: int.tryParse(args['limit']?.toString() ?? '') ?? 8,
        );
      case 'calculate_rda':
        return SaiSkills.calculateRda(
          rateDifference: double.tryParse(args['rate_difference']?.toString() ?? '0') ?? 0,
          quantity: int.tryParse(args['quantity']?.toString() ?? '0') ?? 0,
          invoiceValue: double.tryParse(args['invoice_value']?.toString() ?? ''),
        );
      case 'prepare_deduction':
        return prepareDeduction(
          productName: args['product_name']?.toString() ?? '',
          batchId: args['batch_id']?.toString() ?? '',
          quantity: int.tryParse(args['quantity']?.toString() ?? '0') ?? 0,
          notes: args['notes']?.toString().trim() ?? '',
        );
      case 'prepare_batch_deductions':
        return prepareBatchDeductions(args['items'] as List<dynamic>? ?? []);
      case 'save_user_preference':
        final key = args['key']?.toString().trim() ?? '';
        final value = args['value']?.toString().trim() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) {
          saveMemory(key, value);
          return {'saved': true, 'key': key, 'value': value};
        }
        return {'saved': false, 'error': 'Both key and value are required.'};
      case 'query_inventory_analytics':
        return SaiSkills.queryInventoryAnalytics(
          familyPrefix: args['family_prefix']?.toString() ?? '',
          sortBy: args['sort_by']?.toString() ?? 'lowest_stock',
          limit: int.tryParse(args['limit']?.toString() ?? '') ?? 15,
        );
      default:
        return {'error': 'Unknown tool: $toolName'};
    }
  }

  // -------------------------------------------------------------
  // Live Connectivity Diagnostics
  // -------------------------------------------------------------

  Future<Map<String, dynamic>> testConnectivity() async {
    await init();
    final report = <String, dynamic>{
      'sheets_tracker': {'status': 'unknown'},
      'sheets_deductions': {'status': 'unknown'},
      'gemini_llm': {'status': 'unknown'},
      'apps_script': {'status': 'unknown'},
    };

    Future<void> checkTracker() async {
      try {
        final t0 = DateTime.now().millisecondsSinceEpoch;
        final prods = await GoogleSheetsService().fetchProducts(forceRefresh: true);
        report['sheets_tracker'] = {
          'status': prods.length >= 100 ? 'connected' : 'warning',
          'sku_count': prods.length,
          'latency_ms': DateTime.now().millisecondsSinceEpoch - t0,
        };
      } catch (e) {
        report['sheets_tracker'] = {'status': 'error', 'error': e.toString()};
      }
    }

    Future<void> checkDeductions() async {
      try {
        final t0 = DateTime.now().millisecondsSinceEpoch;
        final logs = await GoogleSheetsService().fetchRecentDeductions();
        report['sheets_deductions'] = {
          'status': logs.isNotEmpty ? 'connected' : 'empty',
          'entry_count': logs.length,
          'latency_ms': DateTime.now().millisecondsSinceEpoch - t0,
        };
      } catch (e) {
        report['sheets_deductions'] = {'status': 'error', 'error': e.toString()};
      }
    }

    Future<void> checkLlm() async {
      if (!hasApiKey) {
        report['gemini_llm'] = {
          'status': 'disabled',
          'message': 'No $activeProviderLabel API key configured',
        };
        return;
      }
      try {
        final t0 = DateTime.now().millisecondsSinceEpoch;
        final body = isGroqActive
            ? {
                'model': groqModel,
                'messages': [
                  {'role': 'user', 'content': 'ping'},
                ],
                'max_tokens': 8,
              }
            : {
                'contents': [
                  {
                    'role': 'user',
                    'parts': [
                      {'text': 'ping'},
                    ],
                  },
                ],
                'generationConfig': {
                  'thinkingConfig': {'thinkingLevel': 'LOW'},
                  'maxOutputTokens': 16,
                },
              };
        final resp = await _postWithFallback(_activeAdapter, body, timeoutSeconds: 10);
        final latency = DateTime.now().millisecondsSinceEpoch - t0;
        if (resp != null && resp.statusCode == 200) {
          report['gemini_llm'] = {
            'status': 'connected',
            'provider': activeProviderLabel,
            'model': activeModel,
            'latency_ms': latency,
          };
        } else {
          report['gemini_llm'] = {
            'status': 'error',
            'message': _lastApiError ?? '$activeProviderLabel endpoint unreachable',
          };
        }
      } catch (e) {
        report['gemini_llm'] = {'status': 'error', 'error': e.toString()};
      }
    }

    Future<void> checkAppsScript() async {
      final scriptUrl = GoogleSheetsService().appsScriptUrl;
      if (scriptUrl.isEmpty) {
        report['apps_script'] = {
          'status': 'offline_ledger',
          'message': 'No Apps Script URL configured. Deductions queue safely in local offline ledger.',
        };
        return;
      }
      try {
        final res = await GoogleSheetsService().testAppsScriptConnection(scriptUrl);
        report['apps_script'] = {
          'status': res['success'] == true ? 'connected' : 'error',
          'url': scriptUrl.length > 40 ? '${scriptUrl.substring(0, 40)}...' : scriptUrl,
          'message': res['message'],
        };
      } catch (e) {
        report['apps_script'] = {'status': 'error', 'error': e.toString()};
      }
    }

    await Future.wait([checkTracker(), checkDeductions(), checkLlm(), checkAppsScript()]);
    return report;
  }

  // -------------------------------------------------------------
  // Main Natural Chat API
  // -------------------------------------------------------------

  Future<AiChatMessage> sendMessage(
    String userText, {
    Uint8List? imageBytes,
    String mimeType = 'image/jpeg',
  }) async {
    await init();
    final displayText = userText.trim().isNotEmpty
        ? userText
        : (imageBytes != null ? 'Scan Deduction Slip' : '');

    addMessage(AiChatMessage(
      id: 'usr_${DateTime.now().millisecondsSinceEpoch}',
      text: displayText,
      isUser: true,
      imageBytes: imageBytes,
    ));

    _checkAndSaveUserMemories(userText);

    final cleanLower = userText.toLowerCase().trim();
    if (cleanLower == '/status' ||
        cleanLower == '/test' ||
        cleanLower == 'test connections' ||
        cleanLower == 'system status') {
      final statusMsg = await _buildDiagnosticsMessage();
      addMessage(statusMsg);
      return statusMsg;
    }

    final hasImage = imageBytes != null && imageBytes.isNotEmpty;
    final resolvedMimeType =
        hasImage ? _detectImageMimeType(imageBytes, fallback: mimeType) : mimeType;

    final Future<List<ProductItem>>? catalogRefreshFuture = hasImage
        ? GoogleSheetsService()
            .fetchProducts(forceRefresh: true)
            .timeout(const Duration(seconds: 3))
            .catchError((_) => GoogleSheetsService().cachedProducts)
        : null;

    if (hasApiKey) {
      try {
        final aiResponse = await _runLlmToolLoop(
          _activeAdapter,
          userText,
          imageBytes: imageBytes,
          mimeType: resolvedMimeType,
          pendingCatalogRefresh: catalogRefreshFuture,
        );
        if (aiResponse != null) {
          addMessage(aiResponse);
          return aiResponse;
        }
      } catch (e) {
        _lastApiError = _sanitizeApiError(e.toString());
        debugPrint('$activeProviderLabel API call failed: $e');
      }
    }

    final errDetail = !hasApiKey
        ? 'No $activeProviderLabel API key is configured.'
        : (_lastApiError ??
            (hasImage
                ? '$activeProviderLabel Vision could not parse this slip image.'
                : 'Unable to reach $activeProviderLabel AI right now.'));

    final errorMsg = AiChatMessage(
      id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
      text: hasImage
          ? 'Could not read the uploaded deduction slip photo ($errDetail).\n\n'
              'Please check your $activeProviderLabel API key in Agent Options and re-send the slip photo.'
          : 'Unable to answer right now ($errDetail)\n\n'
              'Please check your $activeProviderLabel API key in Agent Options so I can reason over your live Google Sheets data.',
      isUser: false,
      isError: true,
      isLocalFallback: true,
    );
    addMessage(errorMsg);
    return errorMsg;
  }

  Future<AiChatMessage> _buildDiagnosticsMessage() async {
    final report = await testConnectivity();
    final tracker = report['sheets_tracker'] as Map<String, dynamic>;
    final deductions = report['sheets_deductions'] as Map<String, dynamic>;
    final llm = report['gemini_llm'] as Map<String, dynamic>;
    final script = report['apps_script'] as Map<String, dynamic>;

    final trackerStr = tracker['status'] == 'connected'
        ? 'Connected (${tracker['sku_count']} live SKUs, ${tracker['latency_ms']}ms)'
        : 'Warning (${tracker['error'] ?? tracker['status']})';
    final dedStr = deductions['status'] == 'connected'
        ? 'Connected (${deductions['entry_count']} entries, ${deductions['latency_ms']}ms)'
        : 'Status: ${deductions['status']}';
    final llmStr = llm['status'] == 'connected'
        ? 'Connected (${llm['provider'] ?? activeProviderLabel}: ${llm['model']}, ${llm['latency_ms']}ms)'
        : 'Disconnected (${llm['message'] ?? llm['error'] ?? llm['status']})';
    final scriptStr = script['status'] == 'connected'
        ? 'Connected (${script['url']})'
        : (script['status'] == 'offline_ledger'
            ? 'Offline Ledger Mode (Deductions queue safely in local ledger)'
            : 'Configured (${script['url'] ?? script['status']})');

    return AiChatMessage(
      id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
      text: '### Live System Diagnostics\n\n'
          '• **Google Sheets Master Tracker**: $trackerStr\n'
          '• **Google Sheets Deduction Log**: $dedStr\n'
          '• **$activeProviderLabel LLM**: $llmStr\n'
          '• **Google Apps Script**: $scriptStr\n\n'
          'Ready for inventory operations.',
      isUser: false,
    );
  }

  String _detectImageMimeType(Uint8List bytes, {String fallback = 'image/jpeg'}) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    if (bytes.length >= 3 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      return 'image/gif';
    }
    return fallback;
  }

  void _checkAndSaveUserMemories(String text) {
    final clean = text.toLowerCase().trim();
    final match = RegExp(
      r'\bremember\s+(?:that\s+)?(?:my\s+)?([\w\s]{2,40}?)\s+(?:is|are|=|:)\s+([^\n]{1,120})',
      caseSensitive: false,
    ).firstMatch(clean);
    if (match != null) {
      final k = match.group(1)?.trim();
      final v = match.group(2)?.trim();
      if (k != null && v != null && k.length > 1) {
        saveMemory(k, v);
      }
    }
  }

  // -------------------------------------------------------------
  // Unified LLM Transport & Multi-Round Tool Loop
  // -------------------------------------------------------------

  Future<http.Response?> _postWithFallback(
    _LlmProviderAdapter adapter,
    Map<String, dynamic> body, {
    int timeoutSeconds = 18,
    bool hasImage = false,
    String? modelOverride,
  }) async {
    if (modelOverride == null) _lastApiError = null;
    final candidates = adapter.candidateModels(
      hasImage: hasImage,
      workingModel: adapter.providerId == providerGroq ? _workingGroqModel : _workingModel,
      modelOverride: modelOverride,
    );

    for (final candidate in candidates) {
      try {
        final r = await _httpClient
            .post(
              adapter.endpointUri(candidate),
              headers: adapter.headers(),
              body: adapter.encodeBody(body, candidate),
            )
            .timeout(Duration(seconds: timeoutSeconds));

        if (r.statusCode == 200) {
          if (modelOverride == null && !hasImage) {
            if (adapter.providerId == providerGroq && _workingGroqModel != candidate) {
              _workingGroqModel = candidate;
              _persistWorkingModel(_prefKeyWorkingGroqModel, candidate);
            } else if (adapter.providerId == providerGemini && _workingModel != candidate) {
              _workingModel = candidate;
              _persistWorkingModel(_prefKeyWorkingModel, candidate);
            }
          }
          if (modelOverride == null) _lastApiError = null;
          return r;
        }

        final apiMsg = _extractApiErrorMessage(r.statusCode, r.body);
        if (modelOverride == null) _lastApiError = apiMsg;

        final failFastBadRequest = r.statusCode == 400 && !adapter.allowFallbackOn400(modelOverride);
        if (failFastBadRequest || r.statusCode == 401 || r.statusCode == 403 || r.statusCode == 429) {
          return null;
        }
      } catch (e) {
        if (modelOverride == null) _lastApiError = _sanitizeApiError(e.toString());
      }
    }
    return null;
  }

  void _persistWorkingModel(String prefKey, String candidate) {
    _prefs.then((p) => p.setString(prefKey, candidate)).catchError((e) {
      debugPrint('Failed to persist working model $candidate: $e');
      return false;
    });
  }

  String _sanitizeApiError(String raw) {
    var clean = raw;
    if (_apiKey.isNotEmpty) clean = clean.replaceAll(_apiKey, '[REDACTED]');
    if (_groqApiKey.isNotEmpty) clean = clean.replaceAll(_groqApiKey, '[REDACTED]');
    return clean;
  }

  String _extractApiErrorMessage(int statusCode, String body) {
    String apiMsg = 'HTTP $statusCode';
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map) {
        final errObj = parsed['error'];
        final errMsg = errObj is Map ? errObj['message']?.toString() : null;
        if (errMsg != null && errMsg.isNotEmpty) {
          apiMsg = 'HTTP $statusCode: $errMsg';
        }
      }
    } catch (_) {}
    return _sanitizeApiError(apiMsg);
  }

  String _buildDynamicTurnContext(String userPrompt, bool hasImage) {
    final memoryLines =
        _userMemories.values.take(8).map((m) => '- ${m['key']}: ${m['value']}').join('\n');
    final memoryBlock = memoryLines.isNotEmpty ? '\n[SAVED USER PREFERENCES]\n$memoryLines\n' : '';
    final stateBlock = conversationState.activeIntent != null
        ? '\n[ACTIVE CONVERSATION STATE]\n'
            '- Active Intent: ${conversationState.activeIntent}\n'
            '- Product: ${conversationState.productName ?? "Not specified"}\n'
            '- Batch: ${conversationState.batchId ?? "Not specified"}\n'
            '- Quantity: ${conversationState.quantity?.toString() ?? "Not specified"}\n'
            '- Awaiting Field: ${conversationState.awaitingField ?? "None"}\n'
            '- Awaiting Confirmation: ${conversationState.awaitingConfirmation}\n'
        : '';

    final lowerPrompt = userPrompt.toLowerCase();
    final needsSnapshot = hasImage ||
        lowerPrompt.contains('deduct') ||
        lowerPrompt.contains('slip') ||
        lowerPrompt.contains('batch') ||
        lowerPrompt.contains('all sku') ||
        lowerPrompt.contains('catalog');
    return SaiSkills.buildDynamicContextBlock(
      episodes: _episodicMemories,
      includeCatalogSnapshot: needsSnapshot,
      memoryBlock: memoryBlock,
      stateBlock: stateBlock,
    );
  }

  List<Map<String, String>> _buildRecentCompactTurns() {
    final turns = <Map<String, String>>[];
    final recentHistory =
        _messages.length > 6 ? _messages.sublist(_messages.length - 6) : _messages;
    for (final m in recentHistory) {
      if (identical(m, _messages.last)) continue;
      final clippedMsg = m.text.length > 450 ? '${m.text.substring(0, 450)}...' : m.text;
      final toolSummaryRaw = m.toolCalls.isNotEmpty
          ? ' [Tools: ${m.toolCalls.map((t) => '${t.name}(${jsonEncode(t.arguments)})').join(', ')}]'
          : '';
      final toolSummary =
          toolSummaryRaw.length > 140 ? '${toolSummaryRaw.substring(0, 140)}...]' : toolSummaryRaw;
      final text = '$clippedMsg$toolSummary'.trim();
      if (text.isEmpty) continue;
      turns.add({'role': m.isUser ? 'user' : 'assistant', 'text': text});
    }
    return turns;
  }

  Future<AiChatMessage?> _runLlmToolLoop(
    _LlmProviderAdapter adapter,
    String userPrompt, {
    Uint8List? imageBytes,
    String mimeType = 'image/jpeg',
    Future<List<ProductItem>>? pendingCatalogRefresh,
  }) async {
    final hasImage = imageBytes != null && imageBytes.isNotEmpty;
    const systemText = '${SaiSkills.staticDomainInstruction}\n\n'
        'RESPONSE STYLE: Be concise, natural, fast, and directly helpful. '
        'Use plain natural prose and clean bullet points (•) without raw ** markdown asterisks.';

    final dynamicCtx = _buildDynamicTurnContext(userPrompt, hasImage);
    final promptText = userPrompt.trim().isNotEmpty
        ? (hasImage
            ? '$userPrompt\n[If this is a deduction slip, call prepare_batch_deductions immediately with all extracted rows so Confirm & Edit cards render.]'
            : userPrompt)
        : (hasImage
            ? 'Analyze this deduction slip photo and IMMEDIATELY call prepare_batch_deductions with all extracted rows in order.'
            : 'Hello');

    final messages = adapter.buildInitialMessages(
      systemInstruction: systemText,
      historyTurns: _buildRecentCompactTurns(),
      userTurnText: '$dynamicCtx\nUSER: $promptText',
      imageBytes: imageBytes,
      mimeType: mimeType,
    );

    String textReply = '';
    Map<String, dynamic>? executedActionCard;
    List<Map<String, dynamic>>? executedActionCards;
    final List<AiToolCall> calls = [];
    int batchValidCount = 0;
    int batchFlaggedCount = 0;
    bool forcedToolRecovery = false;

    for (var round = 0; round < 5; round++) {
      final useTextRecoveryModel = forcedToolRecovery && hasImage;
      final requestMap = adapter.buildRequestMap(
        messages: messages,
        systemInstruction: systemText,
        hasImage: hasImage,
        forceToolChoice: forcedToolRecovery && round > 0 && calls.isEmpty,
        activeModel: activeModel,
      );

      final res = await _postWithFallback(
        adapter,
        requestMap,
        timeoutSeconds: (hasImage && !useTextRecoveryModel) ? 25 : 15,
        hasImage: hasImage && !useTextRecoveryModel,
      );
      if (res == null || res.statusCode != 200) {
        if (round == 0) return null;
        break;
      }

      final outcome = adapter.parseResponse(jsonDecode(res.body) as Map<String, dynamic>);
      if (outcome == null) break;

      if (outcome.toolCalls.isEmpty) {
        if (outcome.text.isNotEmpty) textReply = outcome.text;
        if (!forcedToolRecovery &&
            executedActionCard == null &&
            executedActionCards == null &&
            (hasImage || _hasDeductionIntent(userPrompt)) &&
            _looksLikeDeductionDraft(outcome.text)) {
          forcedToolRecovery = true;
          adapter.appendToolRecoveryTurn(
            messages,
            outcome,
            'Call prepare_batch_deductions (if multiple rows) or prepare_deduction (if 1 row) right now with every product_name, batch_id, and quantity listed above.',
            '$dynamicCtx\nUSER: $userPrompt\n[Extracted slip draft follows]',
          );
          continue;
        }
        break;
      }

      final resultsForRound = <({String callId, String name, Map<String, dynamic> result})>[];
      for (final call in outcome.toolCalls) {
        if (pendingCatalogRefresh != null) {
          await pendingCatalogRefresh;
          pendingCatalogRefresh = null;
        }
        final sw = Stopwatch()..start();
        final toolResult = executeTool(call.name, call.arguments);
        sw.stop();

        calls.add(AiToolCall(
          id: call.id.startsWith('gem_')
              ? 'call_${DateTime.now().millisecondsSinceEpoch}_${calls.length}'
              : call.id,
          name: call.name,
          arguments: call.arguments,
          result: toolResult,
          executionMs: sw.elapsedMilliseconds,
        ));

        if (call.name == 'prepare_deduction' && toolResult.containsKey('productName')) {
          executedActionCard = toolResult;
        } else if (call.name == 'prepare_batch_deductions' &&
            toolResult['readyToLogBatch'] == true) {
          executedActionCards =
              (toolResult['items'] as List<dynamic>).cast<Map<String, dynamic>>();
          batchValidCount = (toolResult['validCount'] as int?) ?? 0;
          batchFlaggedCount = (toolResult['flaggedCount'] as int?) ?? 0;
          recordEpisode(
            'slip_scan',
            'Scanned deduction slip: $batchValidCount ready, $batchFlaggedCount flagged.',
          );
        }

        resultsForRound.add((callId: call.id, name: call.name, result: toolResult));
      }

      if (executedActionCard != null || executedActionCards != null) break;
      adapter.appendToolResults(messages, outcome, resultsForRound);
    }

    if (executedActionCard == null &&
        executedActionCards == null &&
        (hasImage || _hasDeductionIntent(userPrompt)) &&
        _looksLikeDeductionDraft(textReply)) {
      final recovered = _recoverActionCardsFromDraft(textReply);
      executedActionCard = recovered['card'] as Map<String, dynamic>?;
      executedActionCards = recovered['cards'] as List<Map<String, dynamic>>?;
      batchValidCount = (recovered['validCount'] as int?) ?? 0;
      batchFlaggedCount = (recovered['flaggedCount'] as int?) ?? 0;
    }

    if (executedActionCard != null || executedActionCards != null) {
      textReply = _cleanConfirmationQuestionWhenCardsPresent(textReply);
    }

    if (textReply.trim().isEmpty &&
        (executedActionCard != null || executedActionCards != null)) {
      textReply = executedActionCards != null
          ? (batchFlaggedCount > 0
              ? 'Slip read: $batchValidCount ready, $batchFlaggedCount flagged for review below.'
              : 'Slip read successfully: $batchValidCount entries matched. Please confirm below:')
          : 'Verified against live stock. Please confirm the deduction below:';
    }

    if (textReply.trim().isEmpty && calls.isEmpty) return null;

    bool isVerified = false;
    bool selfCorrected = false;
    if (executedActionCard == null &&
        executedActionCards == null &&
        textReply.trim().isNotEmpty) {
      final verdict = await _verifyReplyWithCritic(adapter, userPrompt, textReply, calls);
      textReply = verdict['reply'] as String;
      isVerified = verdict['isVerified'] == true;
      selfCorrected = verdict['selfCorrected'] == true;
    } else if (executedActionCard != null || executedActionCards != null) {
      isVerified = true;
    }

    return AiChatMessage(
      id: 'asst_${DateTime.now().millisecondsSinceEpoch}',
      text: textReply.trim().isNotEmpty ? textReply.trim() : 'Done.',
      isUser: false,
      toolCalls: calls,
      actionCard: executedActionCard,
      actionCards: executedActionCards,
      isVerified: isVerified,
      selfCorrected: selfCorrected,
      provider: adapter.providerId,
    );
  }

  bool _hasDeductionIntent(String prompt) {
    final p = prompt.toLowerCase();
    if (p.contains('history') || p.contains('recent') || p.contains('report')) return false;
    return p.contains('deduct') ||
        p.contains('slip') ||
        p.contains('log this') ||
        p.contains('minus') ||
        p.contains('remove') ||
        p.contains('consume');
  }

  bool _looksLikeDeductionDraft(String text) {
    if (text.trim().isEmpty) return false;
    final lower = text.toLowerCase();
    final hasCue = lower.contains('deduct') ||
        lower.contains('slip') ||
        lower.contains('lock these in') ||
        lower.contains('batch');
    int itemLines = 0;
    final lineRegex = RegExp(
      r'^(?:[•\-\*]|\d+[\.\)])?\s*.+?[:\-–—]\s*\d+(?:\s*units?)?\s*$',
      caseSensitive: false,
    );
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.isNotEmpty && lineRegex.hasMatch(line)) itemLines++;
    }
    return itemLines >= 1 && (hasCue || itemLines >= 2);
  }

  String _cleanConfirmationQuestionWhenCardsPresent(String text) => text
      .replaceAll(
        RegExp(
          r'\n*(?:Should I lock these in\??|Should I log these\??|Would you like me to (?:log|deduct|confirm) these\??)\s*$',
          caseSensitive: false,
        ),
        '',
      )
      .trim();

  Map<String, dynamic> _recoverActionCardsFromDraft(String draft) {
    final parsedItems = <Map<String, dynamic>>[];
    String currentBatch = '';
    final headingBatchRegex = RegExp(
      r'^(?:[•\-\*]|\d+[\.\)])?\s*(?:batch\s*[:#\-]?\s*)?([A-Za-z]{2,5}\s*[-–]\s*\d{3,6})\s*$',
      caseSensitive: false,
    );
    final parenBatchRegex = RegExp(
      r'[\(\[]\s*(?:batch\s*[:#\-]?\s*)?([A-Za-z]{2,5}\s*[-–]\s*[A-Za-z0-9]{2,8})\s*[\)\]]',
      caseSensitive: false,
    );
    final rowRegex = RegExp(
      r'^(?:[•\-\*]|\d+[\.\)])?\s*(.+?)\s*(?:[:\-–—]|qty\s*[:=]?\s*)\s*(\d+)(?:\s*(?:units?|pcs?|bottles?))?\s*$',
      caseSensitive: false,
    );

    for (final rawLine in draft.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final headMatch = headingBatchRegex.firstMatch(line);
      if (headMatch != null && !line.toLowerCase().contains('ml')) {
        currentBatch = headMatch.group(1)!.replaceAll(' ', '').toUpperCase();
        continue;
      }

      final rowMatch = rowRegex.firstMatch(line);
      if (rowMatch == null) continue;

      var prodPart = rowMatch.group(1)!.trim();
      final qty = int.tryParse(rowMatch.group(2) ?? '') ?? 0;
      if (qty <= 0) continue;

      var rowBatch = currentBatch;
      final batchInLine = parenBatchRegex.firstMatch(prodPart);
      if (batchInLine != null) {
        rowBatch = batchInLine.group(1)!.replaceAll(' ', '').toUpperCase();
        prodPart = prodPart.replaceAll(parenBatchRegex, '').trim();
      } else {
        final pipeBatch = RegExp(
          r'\|\s*(?:batch\s*[:#\-]?\s*)?([A-Za-z0-9\-]{3,12})',
          caseSensitive: false,
        ).firstMatch(prodPart);
        if (pipeBatch != null) {
          rowBatch = pipeBatch.group(1)!.trim().toUpperCase();
          prodPart = prodPart.replaceAll(pipeBatch.group(0)!, '').trim();
        }
      }

      if (!RegExp(r'^[A-Za-z]{2,5}\b').hasMatch(prodPart) && rowBatch.contains('-')) {
        final prefix = rowBatch.split('-').first.trim();
        if (prefix.length >= 2) prodPart = '$prefix - $prodPart';
      }

      parsedItems.add({
        'product_name': prodPart,
        'batch_id': rowBatch,
        'quantity': qty,
      });
    }

    if (parsedItems.isEmpty) return {};
    if (parsedItems.length == 1) {
      final single = parsedItems.first;
      final card = prepareDeduction(
        productName: single['product_name'] as String,
        batchId: single['batch_id'] as String,
        quantity: single['quantity'] as int,
      );
      return {'card': card, 'validCount': card['readyToLog'] == true ? 1 : 0};
    }

    final batch = prepareBatchDeductions(parsedItems);
    return {
      'cards': (batch['items'] as List<dynamic>?)?.cast<Map<String, dynamic>>(),
      'validCount': batch['validCount'] ?? 0,
      'flaggedCount': batch['flaggedCount'] ?? 0,
    };
  }

  void _collectNumericValues(dynamic node, Set<double> out) {
    if (node is num) {
      out.add(node.toDouble());
      return;
    }
    if (node is Map) {
      for (final entry in node.entries) {
        final k = entry.key.toString();
        if (k == 'productName' || k == 'batchId' || k == 'date') continue;
        _collectNumericValues(entry.value, out);
      }
      return;
    }
    if (node is List) {
      for (final item in node) {
        _collectNumericValues(item, out);
      }
    }
  }

  bool _canVerifyDeterministically(String draftReply, List<AiToolCall> calls) {
    final hasDigits = RegExp(r'\d').hasMatch(draftReply);
    final hasInventoryClaim = RegExp(
      r'\b(stock|shortage|critical|monitor|adequate|deduct\w*|sync\w*|batch|labels?|remaining|balance|slip)\b',
      caseSensitive: false,
    ).hasMatch(draftReply);

    if (calls.isEmpty) return !hasDigits && !hasInventoryClaim;
    const simpleDeterministicTools = {
      'check_stock',
      'calculate_rda',
      'save_user_preference',
    };
    if (calls.any((c) => !simpleDeterministicTools.contains(c.name))) return false;

    final allowedNums = <double>{};
    for (final c in calls) {
      _collectNumericValues(c.result, allowedNums);
    }

    final cleanedReply = draftReply
        .replaceAll(
          RegExp(r'\b\d+(?:\.\d+)?\s*(?:ml|mg|gm|kg|lt|l)\b', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'[A-Za-z]+-?\d+'), '')
        .replaceAll(',', '');
    final numbers = RegExp(r'\b\d+(?:\.\d+)?\b')
        .allMatches(cleanedReply)
        .map((m) => double.tryParse(m.group(0)!))
        .whereType<double>()
        .toList();
    return numbers.every((n) => allowedNums.any((a) => (a - n).abs() < 0.01));
  }

  Future<Map<String, dynamic>> _verifyReplyWithCritic(
    _LlmProviderAdapter adapter,
    String userPrompt,
    String draftReply,
    List<AiToolCall> calls,
  ) async {
    if (_canVerifyDeterministically(draftReply, calls)) {
      return {'reply': draftReply, 'isVerified': true, 'selfCorrected': false};
    }

    try {
      final products = GoogleSheetsService().cachedProducts;
      final qLower = '$userPrompt $draftReply'.toLowerCase();
      const unitStopwords = {'ml', 'mg', 'gm', 'kg', 'lt', 'l'};
      final relevantProducts = products
          .where((p) {
            final name = p.productName.toLowerCase();
            final tokens = name.split(RegExp(r'[\s\-_/]+')).where(
                  (t) =>
                      t.length >= 2 &&
                      !unitStopwords.contains(t) &&
                      !RegExp(r'^\d+$').hasMatch(t),
                );
            return qLower.contains(name) || tokens.any((t) => qLower.contains(t));
          })
          .take(15)
          .map((p) => {
                'product': p.productName,
                'currentStock': p.currentStock,
                'status': p.stockStatus,
                'alert': p.shortageAlert,
              })
          .toList();

      final evidenceStr = jsonEncode(
        calls.map((c) => {'tool': c.name, 'args': c.arguments, 'result': c.result}).toList(),
      );
      final boundedEvidence =
          evidenceStr.length > 4000 ? evidenceStr.substring(0, 4000) : evidenceStr;
      final snapshotStr = jsonEncode({
        'totalSkus': products.length,
        'matchingRows': relevantProducts,
      });

      const criticSystemPrompt =
          "You are Sai's Metacognitive Verification Critic. "
          'Verify DRAFT_REPLY against TOOL_EVIDENCE and LIVE_SHEET_SNAPSHOT.\n'
          '1. Every SKU name, batch ID, stock count, shortage, and math result must match evidence.\n'
          '2. If any error or unsupported claim exists, set is_accurate=false, list issues, '
          'and write a concise plain-text corrected_reply (no ** markdown).\n'
          '3. Otherwise set is_accurate=true.\n'
          'Respond ONLY with JSON: {"is_accurate": boolean, "issues": [string], "corrected_reply": string}.';
      final criticUserPrompt =
          'USER_QUESTION:\n$userPrompt\n\n'
          'TOOL_EVIDENCE:\n$boundedEvidence\n\n'
          'LIVE_SHEET_SNAPSHOT:\n$snapshotStr\n\n'
          'DRAFT_REPLY:\n$draftReply';

      final res = await _postWithFallback(
        adapter,
        adapter.buildCriticRequest(criticSystemPrompt, criticUserPrompt),
        timeoutSeconds: 8,
        modelOverride: adapter.criticModel,
      );
      if (res == null || res.statusCode != 200) {
        return {'reply': draftReply, 'isVerified': false, 'selfCorrected': false};
      }

      final rawJson = adapter.parseCriticJson(jsonDecode(res.body) as Map<String, dynamic>);
      if (rawJson.trim().isEmpty) {
        return {'reply': draftReply, 'isVerified': false, 'selfCorrected': false};
      }

      final verdict = jsonDecode(rawJson) as Map<String, dynamic>;
      final isAccurate = verdict['is_accurate'] == true;
      final corrected = (verdict['corrected_reply'] ?? '').toString().trim();
      final issues = (verdict['issues'] as List?)
              ?.map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList() ??
          const <String>[];

      if (!isAccurate && corrected.isNotEmpty) {
        recordEpisode(
          'self_correction',
          'Self-corrected answer for "$userPrompt": ${issues.join('; ')}',
        );
        return {'reply': corrected, 'isVerified': true, 'selfCorrected': true};
      }

      return {'reply': draftReply, 'isVerified': isAccurate, 'selfCorrected': false};
    } catch (e) {
      debugPrint('Metacognitive verification skipped: $e');
      return {'reply': draftReply, 'isVerified': false, 'selfCorrected': false};
    }
  }
}
