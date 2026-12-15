import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/product_model.dart';
import 'google_sheets_service.dart';
import 'sai_skills.dart';

class AiToolCall {
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
  final dynamic result;
  final String status; // 'completed', 'executing', 'failed'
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
    id:
        json['id'] as String? ??
        'tool_${DateTime.now().millisecondsSinceEpoch}',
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
  final String? toolName;
  final Map<String, dynamic>? toolArgs;
  final dynamic toolResult;
  final List<AiToolCall> toolCalls;
  final List<AiSource> sources;
  final String? thinking;
  final int? thinkingDurationMs;
  final Map<String, dynamic>? actionCard;
  final List<Map<String, dynamic>>? actionCards;
  final Uint8List? imageBytes;
  final Uint8List? audioBytes;
  final int? audioDurationSeconds;
  final bool isVoiceMessage;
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
    this.toolName,
    this.toolArgs,
    this.toolResult,
    List<AiToolCall>? toolCalls,
    List<AiSource>? sources,
    this.thinking,
    this.thinkingDurationMs,
    this.actionCard,
    this.actionCards,
    this.imageBytes,
    this.audioBytes,
    this.audioDurationSeconds,
    this.isVoiceMessage = false,
    this.isError = false,
    this.isLocalFallback = false,
    this.isVerified = false,
    this.selfCorrected = false,
    this.provider,
  }) : timestamp = timestamp ?? DateTime.now(),
       toolCalls =
           toolCalls ??
           (toolName != null
               ? [
                   AiToolCall(
                     id: 'call_${DateTime.now().millisecondsSinceEpoch}',
                     name: toolName,
                     arguments: toolArgs ?? const {},
                     result: toolResult,
                     status: isError ? 'failed' : 'completed',
                   ),
                 ]
               : const []),
       sources =
           sources ??
           (toolName != null
               ? _generateDefaultSources(toolName, imageBytes != null)
               : const []);

  static List<AiSource> _generateDefaultSources(String tool, bool hasImage) {
    final list = <AiSource>[];
    switch (tool) {
      case 'check_stock':
        list.add(
          const AiSource(
            title: 'Master SKU Catalog',
            type: 'catalog',
            reference: 'Sheet: Label Inventory Tracker (GID 0)',
            snippet: 'Authoritative running in-hand inventory balance for SKU.',
          ),
        );
        break;
      case 'list_critical_shortages':
      case 'analyze_inventory':
        list.add(
          const AiSource(
            title: 'Inventory Health Matrix',
            type: 'sheet',
            reference: 'Analysis: Master Tracker Radar',
            snippet: 'Catalog audit below safety stock thresholds.',
          ),
        );
        break;
      case 'prepare_deduction':
      case 'prepare_batch_deductions':
        list.add(
          const AiSource(
            title: 'Real-time Balance Validator',
            type: 'sheet',
            reference: 'Formula: Current - Requested Deduction',
            snippet: 'Pre-computed projected stock balance before committing.',
          ),
        );
        if (hasImage) {
          list.add(
            const AiSource(
              title: 'Multimodal Vision OCR',
              type: 'vision',
              reference: 'Slip / Carton OCR',
              snippet: 'Extracted batch numbers, line items, and quantities from photo.',
            ),
          );
        }
        break;
      default:
        list.add(
          const AiSource(
            title: 'Google Spreadsheet',
            type: 'sheet',
            reference: 'Label Inventory Tracker',
            snippet: 'Authoritative stock balance and transaction ledger.',
          ),
        );
    }
    return list;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'isUser': isUser,
    'timestamp': timestamp.toIso8601String(),
    'toolName': toolName,
    'toolArgs': toolArgs,
    'toolResult': toolResult,
    'toolCalls': toolCalls.map((t) => t.toJson()).toList(),
    'sources': sources.map((s) => s.toJson()).toList(),
    'thinking': thinking,
    'thinkingDurationMs': thinkingDurationMs,
    'actionCard': actionCard,
    'actionCards': actionCards,
    'isVoiceMessage': isVoiceMessage,
    'audioDurationSeconds': audioDurationSeconds,
    'isError': isError,
    'isLocalFallback': isLocalFallback,
    'isVerified': isVerified,
    'selfCorrected': selfCorrected,
    'provider': provider,
  };

  factory AiChatMessage.fromJson(Map<String, dynamic> json) => AiChatMessage(
    id:
        json['id'] as String? ??
        DateTime.now().millisecondsSinceEpoch.toString(),
    text: json['text'] as String? ?? '',
    isUser: json['isUser'] as bool? ?? false,
    timestamp: json['timestamp'] != null
        ? DateTime.tryParse(json['timestamp'] as String)
        : null,
    toolName: json['toolName'] as String?,
    toolArgs: json['toolArgs'] as Map<String, dynamic>?,
    toolResult: json['toolResult'],
    toolCalls: (json['toolCalls'] as List<dynamic>?)
        ?.map((e) => AiToolCall.fromJson(e as Map<String, dynamic>))
        .toList(),
    sources: (json['sources'] as List<dynamic>?)
        ?.map((e) => AiSource.fromJson(e as Map<String, dynamic>))
        .toList(),
    thinking: json['thinking'] as String?,
    thinkingDurationMs: json['thinkingDurationMs'] as int?,
    actionCard: json['actionCard'] as Map<String, dynamic>?,
    actionCards: (json['actionCards'] as List<dynamic>?)
        ?.cast<Map<String, dynamic>>(),
    isVoiceMessage: json['isVoiceMessage'] as bool? ?? false,
    audioDurationSeconds: json['audioDurationSeconds'] as int?,
    isError: json['isError'] as bool? ?? false,
    isLocalFallback: json['isLocalFallback'] as bool? ?? false,
    isVerified: json['isVerified'] as bool? ?? false,
    selfCorrected: json['selfCorrected'] as bool? ?? false,
    provider: json['provider'] as String?,
  );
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
  String? confirmationToken;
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
    this.confirmationToken,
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
    'confirmation_token': confirmationToken,
    'idempotency_key': idempotencyKey,
    'last_updated': lastUpdated.toIso8601String(),
  };

  factory ConversationState.fromJson(Map<String, dynamic> json) =>
      ConversationState(
        conversationId: json['conversation_id'] as String? ?? 'default',
        activeIntent: json['active_intent'] as String?,
        pendingAction: json['pending_action'] as String?,
        productName: json['product_name'] as String?,
        batchId: json['batch_id'] as String?,
        quantity: json['quantity'] as int?,
        operatorNotes: json['operator_notes'] as String?,
        awaitingField: json['awaiting_field'] as String?,
        awaitingConfirmation: json['awaiting_confirmation'] as bool? ?? false,
        confirmationToken: json['confirmation_token'] as String?,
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
    confirmationToken = null;
    idempotencyKey = null;
    lastUpdated = DateTime.now();
  }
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

  static const String _defaultApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );
  static const String _defaultGroqApiKey = String.fromEnvironment(
    'GROQ_API_KEY',
    defaultValue: '',
  );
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
  String _activeProvider = providerGemini;
  String _apiKey = _defaultApiKey;
  final String _model = _defaultModel;
  String? _workingModel;
  String _groqApiKey = _defaultGroqApiKey;
  String? _workingGroqModel;
  String? _lastGroqModelUsed;
  String? _lastApiError;
  bool _initialized = false;
  Future<void>? _initFuture;

  // Layer 1: Conversation Memory (Active message list, persistent across sessions)
  final List<AiChatMessage> _messages = [];
  List<AiChatMessage> get messages => List.unmodifiable(_messages);

  // Layer 2: Persistent Semantic User Memory & Episodic Event Memory
  final Map<String, Map<String, dynamic>> _userMemories = {};
  final List<Map<String, dynamic>> _episodicMemories = [];

  // Layer 3: Operational Memory (Persistent Multi-Turn Transaction State & Slot Merging)
  ConversationState conversationState = ConversationState(
    conversationId: 'default',
  );

  String? get pendingProductName => conversationState.productName;
  set pendingProductName(String? val) => conversationState.productName = val;

  String? get pendingBatchId => conversationState.batchId;
  set pendingBatchId(String? val) => conversationState.batchId = val;

  int? get pendingQuantity => conversationState.quantity;
  set pendingQuantity(int? val) => conversationState.quantity = val;

  String? get pendingNotes => conversationState.operatorNotes;
  set pendingNotes(String? val) => conversationState.operatorNotes = val;

  String? get confirmationToken => conversationState.confirmationToken;
  set confirmationToken(String? val) =>
      conversationState.confirmationToken = val;

  String? get idempotencyKey => conversationState.idempotencyKey;
  set idempotencyKey(String? val) => conversationState.idempotencyKey = val;

  String get activeProvider => _activeProvider;
  bool get isGroqActive => _activeProvider == providerGroq;
  String get activeProviderLabel => isGroqActive ? 'Groq' : 'Gemini';
  String get apiKey => _apiKey;
  String get groqApiKey => _groqApiKey;
  String get model => _workingModel ?? _model;
  String get groqModel =>
      _lastGroqModelUsed ?? _workingGroqModel ?? _defaultGroqModel;
  String get activeModel => isGroqActive ? groqModel : model;
  bool get hasGeminiKey => _apiKey.trim().isNotEmpty;
  bool get hasGroqKey => _groqApiKey.trim().isNotEmpty;
  bool get hasApiKey => isGroqActive ? hasGroqKey : hasGeminiKey;

  // -------------------------------------------------------------
  // Initialization & Memory Persistence
  // -------------------------------------------------------------

  Future<void> init() async {
    if (_initialized) return;
    _initFuture ??= _performInit();
    await _initFuture;
  }

  Future<void> _performInit() async {
    try {
      final p = await _prefs;

      // 1. Load Active Provider, API Keys & Models
      final savedProvider = p.getString(_prefKeyActiveProvider);
      if (savedProvider == providerGroq || savedProvider == providerGemini) {
        _activeProvider = savedProvider!;
      }

      final savedKey = p.getString(_prefKeyGeminiKey);
      if (savedKey != null && savedKey.isNotEmpty) {
        _apiKey = savedKey;
      }
      final savedGroqKey = p.getString(_prefKeyGroqKey);
      if (savedGroqKey != null && savedGroqKey.isNotEmpty) {
        _groqApiKey = savedGroqKey;
      }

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
      settingsVersion.value++;

      // 2. Load Persistent Conversation Memory
      final savedHistory = p.getString(_prefKeyChatHistory);
      if (savedHistory != null && savedHistory.isNotEmpty) {
        try {
          final List<dynamic> decoded = jsonDecode(savedHistory);
          _messages.clear();
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _messages.add(AiChatMessage.fromJson(item));
            }
          }
        } catch (e) {
          debugPrint('Failed to decode chat history: $e');
        }
      }

      // 3. Load Persistent User Memories
      final savedMemories = p.getString(_prefKeyUserMemories);
      if (savedMemories != null && savedMemories.isNotEmpty) {
        try {
          final Map<String, dynamic> decoded = jsonDecode(savedMemories);
          _userMemories.clear();
          decoded.forEach((k, v) {
            if (v is Map<String, dynamic>) {
              _userMemories[k] = v;
            }
          });
        } catch (e) {
          debugPrint('Failed to decode user memories: $e');
        }
      }

      // 3b. Load Episodic Memory
      final savedEpisodes = p.getString(_prefKeyEpisodicMemories);
      if (savedEpisodes != null && savedEpisodes.isNotEmpty) {
        try {
          final List<dynamic> decoded = jsonDecode(savedEpisodes);
          _episodicMemories.clear();
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              _episodicMemories.add(item);
            }
          }
        } catch (e) {
          debugPrint('Failed to decode episodic memories: $e');
        }
      }

      // 4. Load Persistent Conversation State (Layer 3 Operational Memory)
      final savedState = p.getString(_prefKeyConversationState);
      if (savedState != null && savedState.isNotEmpty) {
        try {
          final Map<String, dynamic> decoded = jsonDecode(savedState);
          conversationState = ConversationState.fromJson(decoded);
        } catch (e) {
          debugPrint('Failed to decode conversation state: $e');
        }
      }
    } catch (e) {
      debugPrint('AiAgentService init error: $e');
    }
    _initialized = true;
  }

  Future<void> _saveChatHistory() async {
    try {
      final p = await _prefs;
      // Retain maximum 30 turns in persistent storage to control storage budget
      final toSave = _messages.length > 30
          ? _messages.sublist(_messages.length - 30)
          : _messages;
      final jsonList = toSave.map((m) => m.toJson()).toList();
      await p.setString(_prefKeyChatHistory, jsonEncode(jsonList));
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
      await p.setString(
        _prefKeyConversationState,
        jsonEncode(conversationState.toJson()),
      );
    } catch (e) {
      debugPrint('Failed to save conversation state: $e');
    }
  }

  // -------------------------------------------------------------
  // Memory Management API (Layer 2 User Memories)
  // -------------------------------------------------------------

  List<Map<String, dynamic>> getMemories() {
    return _userMemories.values.toList();
  }

  List<Map<String, dynamic>> getEpisodicMemories() {
    return List.unmodifiable(_episodicMemories);
  }

  Future<void> recordEpisode(String type, String summary) async {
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
      await p.setString(
        _prefKeyEpisodicMemories,
        jsonEncode(_episodicMemories),
      );
    } catch (e) {
      debugPrint('Failed to save episodic memories: $e');
    }
  }

  Future<void> saveMemory(
    String key,
    String value, [
    String category = 'preference',
  ]) async {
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
    final cleanKey = key.trim().toLowerCase();
    if (_userMemories.containsKey(cleanKey)) {
      _userMemories.remove(cleanKey);
      await _saveUserMemories();
      return true;
    }
    return false;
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
    _activeProvider = provider.trim().toLowerCase() == providerGroq
        ? providerGroq
        : providerGemini;
    _apiKey = geminiApiKey.trim();
    _groqApiKey = groqApiKey.trim();
    _lastApiError = null;
    settingsVersion.value++;
    try {
      final p = await _prefs;
      await p.setString(_prefKeyActiveProvider, _activeProvider);
      await p.setString(_prefKeyGeminiKey, _apiKey);
      await p.setString(_prefKeyGroqKey, _groqApiKey);
    } catch (_) {}
  }

  Future<void> saveProvider(String provider) async {
    final normalized = provider.trim().toLowerCase() == providerGroq
        ? providerGroq
        : providerGemini;
    _activeProvider = normalized;
    _lastApiError = null;
    settingsVersion.value++;
    try {
      final p = await _prefs;
      await p.setString(_prefKeyActiveProvider, _activeProvider);
    } catch (_) {}
  }

  Future<void> saveApiKey(String key) async {
    _apiKey = key.trim();
    settingsVersion.value++;
    try {
      final p = await _prefs;
      await p.setString(_prefKeyGeminiKey, _apiKey);
    } catch (_) {}
  }

  Future<void> saveGroqApiKey(String key) async {
    _groqApiKey = key.trim();
    settingsVersion.value++;
    try {
      final p = await _prefs;
      await p.setString(_prefKeyGroqKey, _groqApiKey);
    } catch (_) {}
  }

  void addMessage(AiChatMessage message) {
    _messages.add(message);
    _saveChatHistory();
  }

  Future<void> persistHistory() => _saveChatHistory();

  Future<void> clearHistory() async {
    _messages.clear();
    clearOperationalMemory();
    final p = await _prefs;
    await p.remove(_prefKeyChatHistory);
  }

  // -------------------------------------------------------------
  // Authoritative Inventory Tools
  // -------------------------------------------------------------

  ProductItem? findMatchingProduct(String rawQuery) {
    final query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return null;
    final products = GoogleSheetsService().cachedProducts;

    String norm(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[\s\-_/]'), '');
    final normQ = norm(query);

    // 1. Exact match
    for (final p in products) {
      if (p.productName.toLowerCase() == query) return p;
    }

    // 2. Normalized match (e.g. fm250ml == fm250ml)
    for (final p in products) {
      if (norm(p.productName) == normQ) return p;
    }

    // 3. Normalized match with unit suffix (e.g. 'fm 250' -> 'fm250' matches 'fm250ml')
    for (final p in products) {
      final pNorm = norm(p.productName);
      if ('${normQ}ml' == pNorm ||
          '${normQ}l' == pNorm ||
          '${normQ}mg' == pNorm) {
        return p;
      }
    }

    // 4. Family + Volume Extraction Match (e.g. 'fm 250' -> fam: 'fm', vol: '250')
    final volMatch = RegExp(r'\b(\d{2,5})\b').firstMatch(query);
    final famMatch = RegExp(r'\b([a-zA-Z]{2,6})\b').firstMatch(query);
    if (volMatch != null && famMatch != null) {
      final vol = volMatch.group(1)!;
      final fam = famMatch.group(1)!.toLowerCase();
      for (final p in products) {
        final pLower = p.productName.toLowerCase();
        final pFam = RegExp(r'\b([a-zA-Z]{2,6})\b').firstMatch(pLower);
        final pVol = RegExp(r'\b(\d{2,5})\b').firstMatch(pLower);
        if (pFam != null &&
            pFam.group(1)!.toLowerCase() == fam &&
            pVol != null &&
            pVol.group(1) == vol) {
          return p;
        }
      }
    }

    // 5. Descriptive variant match (e.g. 'fm pictures', 'rx pictures')
    if (query.contains('picture') || query.contains('pic')) {
      for (final p in products) {
        final pLower = p.productName.toLowerCase();
        if (famMatch != null &&
            pLower.startsWith(famMatch.group(1)!.toLowerCase()) &&
            pLower.contains('picture')) {
          return p;
        }
      }
    }

    // 6. Normalized Substring match (with volume safety check)
    final sorted = List<ProductItem>.from(products)
      ..sort((a, b) => b.productName.length.compareTo(a.productName.length));
    for (final p in sorted) {
      final pNorm = norm(p.productName);
      if (pNorm.contains(normQ) || normQ.contains(pNorm)) {
        if (volMatch != null) {
          final pVol = RegExp(r'\b(\d{2,5})\b').firstMatch(p.productName);
          if (pVol != null && pVol.group(1) != volMatch.group(1)) {
            continue;
          }
        }
        return p;
      }
    }

    return null;
  }

  Map<String, dynamic> checkStock(String skuQuery) {
    final query = skuQuery.trim().toLowerCase();
    if (query.isEmpty) {
      return {'found': false, 'message': 'No product query provided.'};
    }

    final matched = findMatchingProduct(skuQuery);
    if (matched != null) {
      return {
        'found': true,
        'productName': matched.productName,
        'startingStock': matched.startingStock,
        'totalDeducted': matched.totalDeducted,
        'currentStock': matched.currentStock,
        'stockStatus': matched.stockStatus,
        'shortageAlert': matched.shortageAlert,
      };
    }

    final products = GoogleSheetsService().cachedProducts;
    final partials = products
        .where((p) {
          final tokens = query.split(RegExp(r'\s+'));
          return tokens.any(
            (t) => t.length > 2 && p.productName.toLowerCase().contains(t),
          );
        })
        .take(3)
        .toList();

    if (partials.isNotEmpty) {
      return {
        'found': false,
        'message':
            'No exact match for "$skuQuery". Did you mean: ${partials.map((p) => p.productName).join(', ')}?',
        'suggestions': partials.map((p) => p.toJson()).toList(),
      };
    }

    return {
      'found': false,
      'message': 'No product matching "$skuQuery" found in 101 tracked SKUs.',
    };
  }

  Map<String, dynamic> listCriticalShortages([String? filter]) {
    final products = GoogleSheetsService().cachedProducts;
    final critical = products
        .where((p) => p.stockStatus.toLowerCase().contains('critical'))
        .toList();
    final low = products
        .where((p) => p.stockStatus.toLowerCase().contains('low'))
        .toList();
    final monitor = products
        .where((p) => p.stockStatus.toLowerCase().contains('monitor'))
        .toList();

    return {
      'criticalCount': critical.length,
      'lowCount': low.length,
      'monitorCount': monitor.length,
      'criticalItems': critical
          .map(
            (p) => {
              'productName': p.productName,
              'currentStock': p.currentStock,
              'status': p.stockStatus,
              'alert': p.shortageAlert,
            },
          )
          .toList(),
      'lowItems': low
          .map(
            (p) => {
              'productName': p.productName,
              'currentStock': p.currentStock,
              'status': p.stockStatus,
            },
          )
          .toList(),
    };
  }

  Map<String, dynamic> analyzeInventory([String? focus]) {
    final products = GoogleSheetsService().cachedProducts;
    final totalSkus = products.length;
    final totalStock = products.fold<int>(0, (sum, p) => sum + p.currentStock);
    final totalStarting = products.fold<int>(
      0,
      (sum, p) => sum + p.startingStock,
    );
    final totalDeducted = products.fold<int>(
      0,
      (sum, p) => sum + p.totalDeducted,
    );

    final critical = products
        .where((p) => p.stockStatus.toLowerCase().contains('critical'))
        .toList();
    final monitor = products
        .where((p) => p.stockStatus.toLowerCase().contains('monitor'))
        .toList();
    final adequate = products
        .where((p) => p.stockStatus.toLowerCase().contains('adequate'))
        .toList();

    return {
      'totalSkus': totalSkus,
      'totalStock': totalStock,
      'totalStartingStock': totalStarting,
      'totalUnitsDeducted': totalDeducted,
      'criticalCount': critical.length,
      'monitorCount': monitor.length,
      'adequateCount': adequate.length,
    };
  }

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
    final effectiveBatch = cleanBatch.isNotEmpty ? cleanBatch : 'BATCH-01';

    if (quantity <= 0) {
      return {
        'readyToLog': false,
        'error': 'Invalid quantity ($quantity). Must be greater than zero.',
        'productName': productName,
        'batchId': effectiveBatch,
        'quantityDeducted': quantity,
        'notes': notes.trim(),
      };
    }

    var matched = findMatchingProduct(productName);
    if (matched == null && cleanBatch.isNotEmpty) {
      final prefixM = RegExp(r'^([A-Za-z0-9]{2,5})\s*[-–/]')
          .firstMatch(cleanBatch);
      if (prefixM != null) {
        matched = findMatchingProduct('${prefixM.group(1)} $productName');
      }
    }

    if (matched == null) {
      return {
        'readyToLog': false,
        'error':
            'Unrecognized product "$productName". Not found in registered catalog SKUs.',
        'productName': productName,
        'batchId': effectiveBatch,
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
        'batchId': effectiveBatch,
        'quantityDeducted': quantity,
        'currentStock': currentAvailable,
        'notes': notes.trim(),
      };
    }

    final card = {
      'readyToLog': true,
      'productName': matched.productName,
      'batchId': effectiveBatch,
      'quantityDeducted': quantity,
      'currentStock': currentAvailable,
      'projectedRemaining': currentAvailable - quantity,
      'notes': notes.trim(),
      'idempotencyKey': 'idemp_${DateTime.now().millisecondsSinceEpoch}',
    };

    if (updateState) {
      pendingProductName = matched.productName;
      pendingBatchId = effectiveBatch;
      pendingQuantity = quantity;
      pendingNotes = notes;
      confirmationToken =
          'CONF-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      idempotencyKey = card['idempotencyKey'] as String;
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
        final avail =
            runningStock[officialName] ?? (prep['currentStock'] as int);
        if (qty > avail) {
          prep['readyToLog'] = false;
          prep['currentStock'] = avail;
          prep['error'] =
              'Insufficient stock in slip sequence: requested $qty, only $avail left for $officialName.';
          flaggedCount++;
        } else {
          prep['currentStock'] = avail;
          prep['projectedRemaining'] = avail - qty;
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
        return checkStock(args['sku_query']?.toString() ?? '');
      case 'analyze_inventory':
        return analyzeInventory(args['focus']?.toString());
      case 'list_critical_shortages':
        return listCriticalShortages(args['status_filter']?.toString());
      case 'get_recent_deductions':
        return SaiSkills.getRecentDeductions(
          productQuery: args['product_query']?.toString() ?? '',
          batchId: args['batch_id']?.toString() ?? '',
          limit: int.tryParse(args['limit']?.toString() ?? '') ?? 8,
        );
      case 'calculate_rda':
        return SaiSkills.calculateRda(
          rateDifference:
              double.tryParse(args['rate_difference']?.toString() ?? '0') ?? 0,
          quantity: int.tryParse(args['quantity']?.toString() ?? '0') ?? 0,
          invoiceValue: double.tryParse(
            args['invoice_value']?.toString() ?? '',
          ),
        );
      case 'prepare_deduction':
        return prepareDeduction(
          productName: args['product_name']?.toString() ?? '',
          batchId: args['batch_id']?.toString() ?? '',
          quantity: int.tryParse(args['quantity']?.toString() ?? '0') ?? 0,
          notes: args['notes']?.toString().trim() ?? '',
        );
      case 'prepare_batch_deductions':
        final list = args['items'] as List<dynamic>? ?? [];
        return prepareBatchDeductions(list);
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
  // Live Connectivity Diagnostic Test (Sheets, LLM, Apps Script)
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
        final prods = await GoogleSheetsService().fetchProducts(
          forceRefresh: true,
        );
        final latency = DateTime.now().millisecondsSinceEpoch - t0;
        report['sheets_tracker'] = {
          'status': prods.length >= 100 ? 'connected' : 'warning',
          'sku_count': prods.length,
          'latency_ms': latency,
          'sample': prods.take(3).map((p) => p.productName).toList(),
        };
      } catch (e) {
        report['sheets_tracker'] = {'status': 'error', 'error': e.toString()};
      }
    }

    Future<void> checkDeductions() async {
      try {
        final t0 = DateTime.now().millisecondsSinceEpoch;
        final logs = await GoogleSheetsService().fetchRecentDeductions();
        final latency = DateTime.now().millisecondsSinceEpoch - t0;
        report['sheets_deductions'] = {
          'status': logs.isNotEmpty ? 'connected' : 'empty',
          'entry_count': logs.length,
          'latency_ms': latency,
        };
      } catch (e) {
        report['sheets_deductions'] = {
          'status': 'error',
          'error': e.toString(),
        };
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
        final http.Response? resp;
        if (isGroqActive) {
          resp = await _postGroq(
            jsonEncode({
              'model': _workingGroqModel ?? _defaultGroqModel,
              'messages': [
                {'role': 'user', 'content': 'ping'},
              ],
              'max_tokens': 8,
            }),
            timeoutSeconds: 10,
          );
        } else {
          resp = await _postGemini(
            jsonEncode({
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
            }),
            timeoutSeconds: 10,
          );
        }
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
            'message':
                _lastApiError ?? '$activeProviderLabel endpoint unreachable',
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
        final res = await GoogleSheetsService().testAppsScriptConnection(
          scriptUrl,
        );
        report['apps_script'] = {
          'status': res['success'] == true ? 'connected' : 'error',
          'url': scriptUrl.length > 40
              ? '${scriptUrl.substring(0, 40)}...'
              : scriptUrl,
          'message': res['message'],
        };
      } catch (e) {
        report['apps_script'] = {'status': 'error', 'error': e.toString()};
      }
    }

    await Future.wait([
      checkTracker(),
      checkDeductions(),
      checkLlm(),
      checkAppsScript(),
    ]);

    return report;
  }

  // -------------------------------------------------------------
  // Main Natural Chat API (Text, Vision, Audio)
  // -------------------------------------------------------------

  Future<AiChatMessage> sendMessage(
    String userText, {
    Uint8List? imageBytes,
    String mimeType = 'image/jpeg',
    Uint8List? audioBytes,
    int? audioDurationSeconds,
    bool isVoice = false,
  }) async {
    await init();
    final displayText = userText.trim().isNotEmpty
        ? userText
        : (isVoice
              ? '🎙️ Voice message (${audioDurationSeconds ?? 3}s)'
              : (imageBytes != null ? 'Scan Deduction Slip' : ''));

    final userMsg = AiChatMessage(
      id: 'usr_${DateTime.now().millisecondsSinceEpoch}',
      text: displayText,
      isUser: true,
      imageBytes: imageBytes,
      audioBytes: audioBytes,
      audioDurationSeconds: audioDurationSeconds,
      isVoiceMessage: isVoice,
    );
    _messages.add(userMsg);
    _saveChatHistory();

    // Check for user instruction to remember facts
    _checkAndSaveUserMemories(userText);

    final cleanLower = userText.toLowerCase().trim();

    // Check for explicit diagnostic status command
    if (cleanLower == '/status' ||
        cleanLower == '/test' ||
        cleanLower == 'test connections' ||
        cleanLower == 'system status') {
      final statusReport = await testConnectivity();
      final tracker = statusReport['sheets_tracker'] as Map<String, dynamic>;
      final deductions =
          statusReport['sheets_deductions'] as Map<String, dynamic>;
      final llm = statusReport['gemini_llm'] as Map<String, dynamic>;
      final script = statusReport['apps_script'] as Map<String, dynamic>;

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

      final statusMsg = AiChatMessage(
        id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
        text:
            '### 📡 Live System Diagnostics\n\n'
            '• **Google Sheets Master Tracker**: $trackerStr\n'
            '• **Google Sheets Deduction Log**: $dedStr\n'
            '• **$activeProviderLabel LLM**: $llmStr\n'
            '• **Google Apps Script**: $scriptStr\n\n'
            'Ready for inventory operations.',
        isUser: false,
      );
      _messages.add(statusMsg);
      _saveChatHistory();
      return statusMsg;
    }

    // Fast deterministic confirmation/cancellation only when already awaiting confirmation
    final isConfirmOrCancel = [
      'confirm',
      'yes',
      'proceed',
      'log it',
      'go ahead',
      'commit',
      'do it',
      'cancel',
      'abort',
      'stop',
    ].contains(cleanLower);

    if (conversationState.awaitingConfirmation && isConfirmOrCancel) {
      final localResponse = _runLocalSai(userText, imageBytes: imageBytes);
      _messages.add(localResponse);
      _saveChatHistory();
      return localResponse;
    }

    final hasImage = imageBytes != null && imageBytes.isNotEmpty;
    final resolvedMimeType = hasImage
        ? _detectImageMimeType(imageBytes, fallback: mimeType)
        : mimeType;

    // Start live sheet catalog refresh in parallel with Vision OCR so we don't block 1-4s upfront
    final Future<List<ProductItem>>? catalogRefreshFuture = hasImage
        ? GoogleSheetsService()
              .fetchProducts(forceRefresh: true)
              .timeout(const Duration(seconds: 3))
              .catchError((_) => GoogleSheetsService().cachedProducts)
        : null;

    // 1. Live AI reasoning + tool calling using active provider (Gemini or Groq)
    if (hasApiKey) {
      try {
        final aiResponse = isGroqActive
            ? await _callGroqApi(
                userText,
                imageBytes: imageBytes,
                mimeType: resolvedMimeType,
                pendingCatalogRefresh: catalogRefreshFuture,
              )
            : await _callGeminiApi(
                userText,
                imageBytes: imageBytes,
                mimeType: resolvedMimeType,
                pendingCatalogRefresh: catalogRefreshFuture,
              );
        if (aiResponse != null) {
          _messages.add(aiResponse);
          _saveChatHistory();
          return aiResponse;
        }
      } catch (e) {
        _lastApiError = _sanitizeApiError(e.toString());
        debugPrint('$activeProviderLabel API call failed: $e');
      }
    }

    // Never silently ignore an uploaded slip photo or substitute canned answers
    if (hasImage) {
      final errDetail = !hasApiKey
          ? 'No $activeProviderLabel API key is configured.'
          : (_lastApiError ??
                '$activeProviderLabel Vision could not parse this slip image.');
      final errorMsg = AiChatMessage(
        id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
        text:
            'Could not read the uploaded deduction slip photo ($errDetail).\n\n'
            'Please check your $activeProviderLabel API key in Agent Options or Settings -> Sai AI Assistant and re-send the slip photo.',
        isUser: false,
        isError: true,
        isLocalFallback: true,
      );
      _messages.add(errorMsg);
      _saveChatHistory();
      return errorMsg;
    }

    final errReason = !hasApiKey
        ? 'No $activeProviderLabel API key is configured.'
        : (_lastApiError ??
              'Unable to reach $activeProviderLabel AI right now.');
    final errorResponse = AiChatMessage(
      id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
      text:
          'Unable to answer right now ($errReason)\n\n'
          'Please check your $activeProviderLabel API key in Agent Options or Settings -> Sai AI Assistant so I can reason directly over your live Google Sheets data.',
      isUser: false,
      isError: true,
      isLocalFallback: true,
    );
    _messages.add(errorResponse);
    _saveChatHistory();
    return errorResponse;
  }

  String _detectImageMimeType(
    Uint8List bytes, {
    String fallback = 'image/jpeg',
  }) {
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
    if (bytes.length >= 3 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'image/gif';
    }
    return fallback;
  }

  void _checkAndSaveUserMemories(String text) {
    final clean = text.toLowerCase().trim();
    final rememberMatch = RegExp(
      r'\bremember\s+(?:that\s+)?(?:my\s+)?([\w\s]{2,40}?)\s+(?:is|are|=|:)\s+([^\n]{1,120})',
      caseSensitive: false,
    ).firstMatch(clean);
    if (rememberMatch != null) {
      final k = rememberMatch.group(1)?.trim();
      final v = rememberMatch.group(2)?.trim();
      if (k != null && v != null && k.length > 1) {
        saveMemory(k, v);
      }
    }
  }

  // -------------------------------------------------------------
  // Gemini Multimodal & Function Calling Implementation
  // -------------------------------------------------------------

  Future<http.Response?> _postGemini(
    String requestBody, {
    int timeoutSeconds = 18,
    String? modelOverride,
  }) async {
    if (modelOverride == null) {
      _lastApiError = null;
    }
    final candidateModels = modelOverride != null
        ? <String>{modelOverride, 'gemini-3.6-flash', 'gemini-4-argon'}.toList()
        : <String>{
            ?_workingModel,
            _model,
            'gemini-4-argon',
            'gemini-4-hydrogen',
            'gemini-3.6-flash',
            _fastLiteModel,
            'gemini-flash-latest',
          }.toList();

    for (final candidate in candidateModels) {
      final candidateUrl = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$candidate:generateContent?key=$_apiKey',
      );
      try {
        final r = await _httpClient
            .post(
              candidateUrl,
              headers: {'Content-Type': 'application/json'},
              body: requestBody,
            )
            .timeout(Duration(seconds: timeoutSeconds));

        if (r.statusCode == 200) {
          if (modelOverride == null && _workingModel != candidate) {
            _workingModel = candidate;
            _prefs
                .then((p) => p.setString(_prefKeyWorkingModel, candidate))
                .catchError((_) => false);
          }
          if (modelOverride == null) {
            _lastApiError = null;
          }
          return r;
        }
        String apiMsg = 'HTTP ${r.statusCode}';
        try {
          final parsed = jsonDecode(r.body);
          if (parsed is Map) {
            final errObj = parsed['error'];
            final errMsg = errObj is Map ? errObj['message']?.toString() : null;
            if (errMsg != null && errMsg.isNotEmpty) {
              apiMsg = 'HTTP ${r.statusCode}: $errMsg';
            }
          }
        } catch (_) {}
        if (modelOverride == null) {
          _lastApiError = _sanitizeApiError(apiMsg);
        }
        // Fail fast on auth or rate limits; allow modelOverride to fall back on 400 (model-specific schema/config)
        final failFastBadRequest = r.statusCode == 400 && modelOverride == null;
        if (failFastBadRequest ||
            r.statusCode == 401 ||
            r.statusCode == 403 ||
            r.statusCode == 429) {
          return null;
        }
      } catch (e) {
        if (modelOverride == null) {
          _lastApiError = _sanitizeApiError(e.toString());
        }
      }
    }
    return null;
  }

  String _sanitizeApiError(String raw) {
    var clean = raw;
    if (_apiKey.isNotEmpty) {
      clean = clean.replaceAll(_apiKey, '[REDACTED]');
    }
    if (_groqApiKey.isNotEmpty) {
      clean = clean.replaceAll(_groqApiKey, '[REDACTED]');
    }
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

  String _stripThinkTags(String text) {
    return text
        .replaceAll(
          RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false),
          '',
        )
        .trim();
  }

  String _buildDynamicTurnContext(String userPrompt, bool hasImage) {
    final memoryLines = _userMemories.values
        .take(8)
        .map((m) => '- ${m['key']}: ${m['value']}')
        .join('\n');
    final memoryBlock = memoryLines.isNotEmpty
        ? '\n[SAVED USER PREFERENCES]\n$memoryLines\n'
        : '';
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
    final needsSnapshot =
        hasImage ||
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
    final recentHistory = _messages.length > 6
        ? _messages.sublist(_messages.length - 6)
        : _messages;
    for (final m in recentHistory) {
      if (identical(m, _messages.last)) continue;
      final clippedMsg = m.text.length > 450
          ? '${m.text.substring(0, 450)}...'
          : m.text;
      final toolSummaryRaw = m.toolCalls.isNotEmpty
          ? ' [Tools: ${m.toolCalls.map((t) => '${t.name}(${jsonEncode(t.arguments)})').join(', ')}]'
          : '';
      final toolSummary = toolSummaryRaw.length > 140
          ? '${toolSummaryRaw.substring(0, 140)}...]'
          : toolSummaryRaw;
      final text = '$clippedMsg$toolSummary'.trim();
      if (text.isEmpty) continue;
      turns.add({'role': m.isUser ? 'user' : 'assistant', 'text': text});
    }
    return turns;
  }

  Future<http.Response?> _postGroq(
    String requestBody, {
    int timeoutSeconds = 18,
    bool hasImage = false,
    String? modelOverride,
  }) async {
    if (modelOverride == null) {
      _lastApiError = null;
    }
    final List<String> candidateModels;
    if (modelOverride != null) {
      candidateModels = <String>{
        modelOverride,
        _fastGroqCriticModel,
        'llama-3.3-70b-versatile',
      }.toList();
    } else if (hasImage) {
      candidateModels = <String>{...groqVisionModels}.toList();
    } else {
      candidateModels = <String>{
        ?_workingGroqModel,
        _defaultGroqModel,
        'llama-3.3-70b-versatile',
        'qwen/qwen3-32b',
        _fastGroqCriticModel,
      }.toList();
    }

    Map<String, dynamic>? decodedBody;
    try {
      decodedBody = jsonDecode(requestBody) as Map<String, dynamic>;
    } catch (_) {}

    final groqUri = Uri.parse(
      'https://api.groq.com/openai/v1/chat/completions',
    );
    for (final candidate in candidateModels) {
      final bodyForCandidate = decodedBody != null
          ? jsonEncode({...decodedBody, 'model': candidate})
          : requestBody;
      try {
        final r = await _httpClient
            .post(
              groqUri,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $_groqApiKey',
              },
              body: bodyForCandidate,
            )
            .timeout(Duration(seconds: timeoutSeconds));

        if (r.statusCode == 200) {
          if (modelOverride == null &&
              !hasImage &&
              _workingGroqModel != candidate) {
            _workingGroqModel = candidate;
            _prefs
                .then((p) => p.setString(_prefKeyWorkingGroqModel, candidate))
                .catchError((_) => false);
          }
          if (modelOverride == null) {
            _lastApiError = null;
            _lastGroqModelUsed = candidate;
          }
          return r;
        }
        final sanitized = _extractApiErrorMessage(r.statusCode, r.body);
        if (modelOverride == null) {
          _lastApiError = sanitized;
        }
        if (r.statusCode == 401 || r.statusCode == 403 || r.statusCode == 429) {
          return null;
        }
      } catch (e) {
        if (modelOverride == null) {
          _lastApiError = _sanitizeApiError(e.toString());
        }
      }
    }
    return null;
  }

  Future<AiChatMessage?> _callGroqApi(
    String userPrompt, {
    Uint8List? imageBytes,
    String mimeType = 'image/jpeg',
    Future<List<ProductItem>>? pendingCatalogRefresh,
  }) async {
    final hasImage = imageBytes != null && imageBytes.isNotEmpty;
    const systemText =
        '${SaiSkills.staticDomainInstruction}\n\n'
        'RESPONSE STYLE: Be concise, natural, fast, and directly helpful. '
        'Use plain natural prose and clean bullet points (•) without raw ** markdown asterisks.';

    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemText},
      for (final t in _buildRecentCompactTurns())
        {'role': t['role'], 'content': t['text']},
    ];

    final dynamicCtx = _buildDynamicTurnContext(userPrompt, hasImage);
    final promptText = userPrompt.trim().isNotEmpty
        ? (hasImage
            ? '$userPrompt\n[If this is a deduction slip, call prepare_batch_deductions immediately with all extracted rows so Confirm & Edit cards render.]'
            : userPrompt)
        : (hasImage
              ? 'Analyze this deduction slip photo and IMMEDIATELY call prepare_batch_deductions with all extracted rows in order.'
              : 'Hello');

    if (hasImage) {
      messages.add({
        'role': 'user',
        'content': [
          {'type': 'text', 'text': '$dynamicCtx\nUSER: $promptText'},
          {
            'type': 'image_url',
            'image_url': {
              'url': 'data:$mimeType;base64,${base64Encode(imageBytes)}',
            },
          },
        ],
      });
    } else {
      messages.add({
        'role': 'user',
        'content': '$dynamicCtx\nUSER: $promptText',
      });
    }

    String textReply = '';
    Map<String, dynamic>? executedActionCard;
    List<Map<String, dynamic>>? executedActionCards;
    final List<AiToolCall> calls = [];
    int batchValidCount = 0;
    int batchFlaggedCount = 0;
    bool forcedToolRecovery = false;

    for (var round = 0; round < 5; round++) {
      final useTextRecoveryModel = forcedToolRecovery && hasImage;
      final requestBody = jsonEncode({
        'model': _workingGroqModel ?? _defaultGroqModel,
        'messages': messages,
        'tools': SaiSkills.openAiTools,
        'tool_choice': forcedToolRecovery && round > 0 && calls.isEmpty
            ? 'required'
            : 'auto',
        'max_tokens': 2048,
      });

      final res = await _postGroq(
        requestBody,
        timeoutSeconds: (hasImage && !useTextRecoveryModel) ? 25 : 15,
        hasImage: hasImage && !useTextRecoveryModel,
      );
      if (res == null || res.statusCode != 200) {
        if (round == 0) return null;
        break;
      }

      final data = jsonDecode(res.body);
      final choices = data['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) break;
      final messageObj = choices[0]['message'] as Map<String, dynamic>?;
      if (messageObj == null) break;

      final rawContent = messageObj['content']?.toString() ?? '';
      final cleanedContent = _stripThinkTags(rawContent);
      final toolCallsRaw = messageObj['tool_calls'] as List<dynamic>?;

      if (toolCallsRaw == null || toolCallsRaw.isEmpty) {
        if (cleanedContent.isNotEmpty) {
          textReply = cleanedContent;
        }
        if (!forcedToolRecovery &&
            executedActionCard == null &&
            executedActionCards == null &&
            (hasImage || _hasDeductionIntent(userPrompt)) &&
            _looksLikeDeductionDraft(cleanedContent)) {
          forcedToolRecovery = true;
          // Convert image payload to plain text for tool-capable text models
          for (final m in messages) {
            if (m['content'] is List) {
              m['content'] =
                  '$dynamicCtx\nUSER: $userPrompt\n[Extracted slip draft follows]';
            }
          }
          messages.add({'role': 'assistant', 'content': cleanedContent});
          messages.add({
            'role': 'user',
            'content':
                'Call prepare_batch_deductions (if multiple rows) or prepare_deduction (if 1 row) right now with every product_name, batch_id, and quantity listed above.',
          });
          continue;
        }
        break;
      }

      messages.add(messageObj);
      for (final tc in toolCallsRaw) {
        if (tc is! Map<String, dynamic>) continue;
        if (pendingCatalogRefresh != null) {
          await pendingCatalogRefresh;
          pendingCatalogRefresh = null;
        }
        final callId = tc['id']?.toString() ?? 'groq_call_${calls.length}';
        final fn = (tc['function'] as Map<String, dynamic>?) ?? {};
        final name = fn['name']?.toString() ?? '';
        Map<String, dynamic> args = {};
        final rawArgs = fn['arguments'];
        if (rawArgs is String && rawArgs.trim().isNotEmpty) {
          try {
            final decoded = jsonDecode(rawArgs);
            if (decoded is Map<String, dynamic>) args = decoded;
          } catch (_) {}
        } else if (rawArgs is Map<String, dynamic>) {
          args = rawArgs;
        }

        final sw = Stopwatch()..start();
        final toolResult = executeTool(name, args);
        sw.stop();

        calls.add(
          AiToolCall(
            id: callId,
            name: name,
            arguments: args,
            result: toolResult,
            executionMs: sw.elapsedMilliseconds,
          ),
        );

        if (name == 'prepare_deduction' &&
            toolResult.containsKey('productName')) {
          executedActionCard = toolResult;
        } else if (name == 'prepare_batch_deductions' &&
            toolResult['readyToLogBatch'] == true) {
          executedActionCards = (toolResult['items'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
          batchValidCount = (toolResult['validCount'] as int?) ?? 0;
          batchFlaggedCount = (toolResult['flaggedCount'] as int?) ?? 0;
          recordEpisode(
            'slip_scan',
            'Scanned deduction slip: $batchValidCount ready, $batchFlaggedCount flagged.',
          );
        }

        messages.add({
          'role': 'tool',
          'tool_call_id': callId,
          'content': jsonEncode(toolResult),
        });
      }

      if (executedActionCard != null || executedActionCards != null) {
        break;
      }
    }

    // Deterministic fallback if vision/text model listed rows without calling prepare_* tools
    if (executedActionCard == null &&
        executedActionCards == null &&
        (hasImage || _hasDeductionIntent(userPrompt)) &&
        _looksLikeDeductionDraft(textReply)) {
      final recovered = _recoverActionCardsFromDraft(textReply);
      executedActionCard = recovered['card'] as Map<String, dynamic>?;
      executedActionCards =
          recovered['cards'] as List<Map<String, dynamic>>?;
      batchValidCount = (recovered['validCount'] as int?) ?? 0;
      batchFlaggedCount = (recovered['flaggedCount'] as int?) ?? 0;
    }

    if (executedActionCard != null || executedActionCards != null) {
      textReply = _cleanConfirmationQuestionWhenCardsPresent(textReply);
    }

    if (textReply.trim().isEmpty &&
        (executedActionCard != null || executedActionCards != null)) {
      if (executedActionCards != null) {
        textReply = batchFlaggedCount > 0
            ? 'Slip read: $batchValidCount ready, $batchFlaggedCount flagged for review below.'
            : 'Slip read successfully: $batchValidCount entries matched. Please confirm below:';
      } else {
        textReply =
            'Verified against live stock. Please confirm the deduction below:';
      }
    }

    if (textReply.trim().isEmpty && calls.isEmpty) {
      return null;
    }

    bool isVerified = false;
    bool selfCorrected = false;
    if (executedActionCard == null &&
        executedActionCards == null &&
        textReply.trim().isNotEmpty) {
      final verdict = await _verifyReplyWithCritic(
        userPrompt,
        textReply,
        calls,
        useGroq: true,
      );
      textReply = verdict['reply'] as String;
      isVerified = verdict['isVerified'] == true;
      selfCorrected = verdict['selfCorrected'] == true;
    } else if (executedActionCard != null || executedActionCards != null) {
      isVerified = true;
    }

    return breakLoopMessage(
      textReply,
      calls,
      executedActionCard,
      executedActionCards,
      isVerified: isVerified,
      selfCorrected: selfCorrected,
      provider: providerGroq,
    );
  }

  Future<AiChatMessage?> _callGeminiApi(
    String userPrompt, {
    Uint8List? imageBytes,
    String mimeType = 'image/jpeg',
    Future<List<ProductItem>>? pendingCatalogRefresh,
  }) async {
    final hasImage = imageBytes != null && imageBytes.isNotEmpty;

    // Static constant prefix so Gemini implicit context caching hits across every turn
    const systemInstruction = {
      'parts': [
        {
          'text':
              '${SaiSkills.staticDomainInstruction}\n\n'
              'RESPONSE STYLE: Be concise, natural, fast, and directly helpful. '
              'Use plain natural prose and clean bullet points (•) without raw ** markdown asterisks.',
        },
      ],
    };

    final List<Map<String, dynamic>> contents = [
      for (final t in _buildRecentCompactTurns())
        {
          'role': t['role'] == 'user' ? 'user' : 'model',
          'parts': [
            {'text': t['text']},
          ],
        },
    ];

    final dynamicCtx = _buildDynamicTurnContext(userPrompt, hasImage);

    final List<Map<String, dynamic>> userParts = [];
    if (hasImage) {
      userParts.add({
        'inline_data': {
          'mime_type': mimeType,
          'data': base64Encode(imageBytes),
        },
      });
    }

    final promptText = userPrompt.trim().isNotEmpty
        ? userPrompt
        : (hasImage
              ? 'Analyze this photo and extract any deduction items.'
              : 'Hello');
    userParts.add({'text': '$dynamicCtx\nUSER: $promptText'});
    contents.add({'role': 'user', 'parts': userParts});

    String textReply = '';
    Map<String, dynamic>? executedActionCard;
    List<Map<String, dynamic>>? executedActionCards;
    final List<AiToolCall> calls = [];

    // Multi-turn tool-calling loop (up to 5 rounds) with LOW thinking for fast inference
    int batchValidCount = 0;
    int batchFlaggedCount = 0;
    final thinkingLevel = hasImage ? 'MEDIUM' : 'LOW';
    bool forcedToolRecovery = false;

    for (var round = 0; round < 5; round++) {
      final requestMap = <String, dynamic>{
        'contents': contents,
        'tools': [
          {'function_declarations': SaiSkills.toolDeclarations},
        ],
        'system_instruction': systemInstruction,
        'generationConfig': {
          'thinkingConfig': {'thinkingLevel': thinkingLevel},
          'maxOutputTokens': 2048,
        },
      };
      if (forcedToolRecovery && round > 0 && calls.isEmpty) {
        requestMap['tool_config'] = {
          'function_calling_config': {
            'mode': 'ANY',
            'allowed_function_names': [
              'prepare_batch_deductions',
              'prepare_deduction',
            ],
          },
        };
      }
      final requestBody = jsonEncode(requestMap);

      final res = await _postGemini(
        requestBody,
        timeoutSeconds: hasImage ? 25 : 15,
      );
      if (res == null || res.statusCode != 200) {
        if (round == 0) return null;
        break;
      }

      final data = jsonDecode(res.body);
      final candidates = data['candidates'] as List<dynamic>?;
      if (candidates == null || candidates.isEmpty) break;

      final content = candidates[0]['content'] as Map<String, dynamic>?;
      final parts = content?['parts'] as List<dynamic>?;
      if (parts == null || parts.isEmpty) break;

      final List<Map<String, dynamic>> functionResponses = [];
      for (final part in parts) {
        if (part is! Map<String, dynamic>) continue;
        if (part.containsKey('text')) {
          textReply += part['text'] as String;
        } else if (part.containsKey('functionCall')) {
          if (pendingCatalogRefresh != null) {
            await pendingCatalogRefresh;
            pendingCatalogRefresh = null;
          }
          final fn = part['functionCall'] as Map<String, dynamic>;
          final name = fn['name'] as String;
          final args = (fn['args'] as Map<String, dynamic>?) ?? {};
          final sw = Stopwatch()..start();
          final toolResult = executeTool(name, args);
          sw.stop();

          calls.add(
            AiToolCall(
              id: 'call_${DateTime.now().millisecondsSinceEpoch}_${calls.length}',
              name: name,
              arguments: args,
              result: toolResult,
              executionMs: sw.elapsedMilliseconds,
            ),
          );

          if (name == 'prepare_deduction' &&
              toolResult.containsKey('productName')) {
            executedActionCard = toolResult;
          } else if (name == 'prepare_batch_deductions' &&
              toolResult['readyToLogBatch'] == true) {
            executedActionCards = (toolResult['items'] as List<dynamic>)
                .cast<Map<String, dynamic>>();
            batchValidCount = (toolResult['validCount'] as int?) ?? 0;
            batchFlaggedCount = (toolResult['flaggedCount'] as int?) ?? 0;
            recordEpisode(
              'slip_scan',
              'Scanned deduction slip: $batchValidCount ready, $batchFlaggedCount flagged.',
            );
          }

          functionResponses.add({
            'functionResponse': {
              'name': name,
              'response': {'result': toolResult},
            },
          });
        }
      }

      if (functionResponses.isEmpty &&
          !forcedToolRecovery &&
          executedActionCard == null &&
          executedActionCards == null &&
          (hasImage || _hasDeductionIntent(userPrompt)) &&
          _looksLikeDeductionDraft(textReply)) {
        forcedToolRecovery = true;
        contents.add({'role': 'model', 'parts': parts});
        contents.add({
          'role': 'user',
          'parts': [
            {
              'text':
                  'Call prepare_batch_deductions (if multiple rows) or prepare_deduction (if 1 row) right now for every item listed above.',
            },
          ],
        });
        continue;
      }

      // Return immediately if an interactive confirmation card is ready or no tools were called
      if (functionResponses.isEmpty ||
          executedActionCard != null ||
          executedActionCards != null) {
        break;
      }

      // Feed tool results back to Gemini for fast grounded synthesis
      contents.add({'role': 'model', 'parts': parts});
      contents.add({'role': 'user', 'parts': functionResponses});
    }

    if (executedActionCard == null &&
        executedActionCards == null &&
        (hasImage || _hasDeductionIntent(userPrompt)) &&
        _looksLikeDeductionDraft(textReply)) {
      final recovered = _recoverActionCardsFromDraft(textReply);
      executedActionCard = recovered['card'] as Map<String, dynamic>?;
      executedActionCards =
          recovered['cards'] as List<Map<String, dynamic>>?;
      batchValidCount = (recovered['validCount'] as int?) ?? 0;
      batchFlaggedCount = (recovered['flaggedCount'] as int?) ?? 0;
    }

    if (executedActionCard != null || executedActionCards != null) {
      textReply = _cleanConfirmationQuestionWhenCardsPresent(textReply);
    }

    if (textReply.trim().isEmpty &&
        (executedActionCard != null || executedActionCards != null)) {
      if (executedActionCards != null) {
        textReply = batchFlaggedCount > 0
            ? 'Slip read: $batchValidCount ready, $batchFlaggedCount flagged for review below.'
            : 'Slip read successfully: $batchValidCount entries matched. Please confirm below:';
      } else {
        textReply =
            'Verified against live stock. Please confirm the deduction below:';
      }
    }

    if (textReply.trim().isEmpty && calls.isEmpty) {
      return null;
    }

    bool isVerified = false;
    bool selfCorrected = false;
    if (executedActionCard == null &&
        executedActionCards == null &&
        textReply.trim().isNotEmpty) {
      final verdict = await _verifyReplyWithCritic(
        userPrompt,
        textReply,
        calls,
      );
      textReply = verdict['reply'] as String;
      isVerified = verdict['isVerified'] == true;
      selfCorrected = verdict['selfCorrected'] == true;
    } else if (executedActionCard != null || executedActionCards != null) {
      isVerified = true;
    }

    return breakLoopMessage(
      textReply,
      calls,
      executedActionCard,
      executedActionCards,
      isVerified: isVerified,
      selfCorrected: selfCorrected,
      provider: providerGemini,
    );
  }

  AiChatMessage breakLoopMessage(
    String textReply,
    List<AiToolCall> calls,
    Map<String, dynamic>? executedActionCard,
    List<Map<String, dynamic>>? executedActionCards, {
    bool isVerified = false,
    bool selfCorrected = false,
    String? provider,
  }) {
    return AiChatMessage(
      id: 'asst_${DateTime.now().millisecondsSinceEpoch}',
      text: textReply.trim().isNotEmpty ? textReply.trim() : 'Done.',
      isUser: false,
      toolCalls: calls,
      actionCard: executedActionCard,
      actionCards: executedActionCards,
      isVerified: isVerified,
      selfCorrected: selfCorrected,
      provider: provider,
    );
  }

  bool _hasDeductionIntent(String prompt) {
    final p = prompt.toLowerCase();
    if (p.contains('history') || p.contains('recent') || p.contains('report')) {
      return false;
    }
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
      if (line.isNotEmpty && lineRegex.hasMatch(line)) {
        itemLines++;
      }
    }
    return itemLines >= 1 && (hasCue || itemLines >= 2);
  }

  String _cleanConfirmationQuestionWhenCardsPresent(String text) {
    final cleaned = text
        .replaceAll(
          RegExp(
            r'\n*(?:Should I lock these in\??|Should I log these\??|Would you like me to (?:log|deduct|confirm) these\??)\s*$',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    return cleaned;
  }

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

      // If prodPart is just volume like "250 mL" and batch prefix is known (e.g. "LL-2601"), prepend prefix
      if (!RegExp(r'^[A-Za-z]{2,5}\b').hasMatch(prodPart) &&
          rowBatch.contains('-')) {
        final prefix = rowBatch.split('-').first.trim();
        if (prefix.length >= 2) {
          prodPart = '$prefix - $prodPart';
        }
      }

      parsedItems.add({
        'product_name': prodPart,
        'batch_id': rowBatch.isNotEmpty ? rowBatch : 'BATCH-01',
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
    final items = (batch['items'] as List<dynamic>?)?.cast<Map<String, dynamic>>();
    return {
      'cards': items,
      'validCount': batch['validCount'] ?? 0,
      'flaggedCount': batch['flaggedCount'] ?? 0,
    };
  }

  void _collectNumericValues(dynamic node, Set<double> out, {String? keyName}) {
    if (node is num) {
      out.add(node.toDouble());
      return;
    }
    if (node is Map) {
      for (final entry in node.entries) {
        final k = entry.key.toString();
        // Skip product/batch name strings so volume numbers like "250" don't satisfy stock checks
        if (k == 'productName' || k == 'batchId' || k == 'date') continue;
        _collectNumericValues(entry.value, out, keyName: k);
      }
      return;
    }
    if (node is List) {
      for (final item in node) {
        _collectNumericValues(item, out, keyName: keyName);
      }
    }
  }

  /// Instant deterministic verification before paying an LLM critic round-trip.
  bool _canVerifyDeterministically(String draftReply, List<AiToolCall> calls) {
    final hasDigits = RegExp(r'\d').hasMatch(draftReply);
    final hasInventoryClaim = RegExp(
      r'\b(stock|shortage|critical|monitor|adequate|deduct\w*|sync\w*|batch|labels?|remaining|balance|slip)\b',
      caseSensitive: false,
    ).hasMatch(draftReply);

    if (calls.isEmpty) {
      return !hasDigits && !hasInventoryClaim;
    }
    const simpleDeterministicTools = {
      'check_stock',
      'calculate_rda',
      'save_user_preference',
    };
    if (calls.any((c) => !simpleDeterministicTools.contains(c.name))) {
      return false;
    }

    final allowedNums = <double>{};
    for (final c in calls) {
      _collectNumericValues(c.result, allowedNums);
    }

    // Strip SKU name volume tags (e.g. "250 mL", "500ml", "B-101") before checking standalone numbers
    final cleanedReply = draftReply
        .replaceAll(
          RegExp(
            r'\b\d+(?:\.\d+)?\s*(?:ml|mg|gm|kg|lt|l)\b',
            caseSensitive: false,
          ),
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

  /// Metacognitive critic pass verifying factual accuracy and math against live Sheets + tool outputs.
  Future<Map<String, dynamic>> _verifyReplyWithCritic(
    String userPrompt,
    String draftReply,
    List<AiToolCall> calls, {
    bool useGroq = false,
  }) async {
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
            final tokens = name
                .split(RegExp(r'[\s\-_/]+'))
                .where(
                  (t) =>
                      t.length >= 2 &&
                      !unitStopwords.contains(t) &&
                      !RegExp(r'^\d+$').hasMatch(t),
                );
            return qLower.contains(name) ||
                tokens.any((t) => qLower.contains(t));
          })
          .take(15)
          .map(
            (p) => {
              'product': p.productName,
              'currentStock': p.currentStock,
              'status': p.stockStatus,
              'alert': p.shortageAlert,
            },
          )
          .toList();

      final evidenceList = calls
          .map((c) => {'tool': c.name, 'args': c.arguments, 'result': c.result})
          .toList();
      final evidenceStr = jsonEncode(evidenceList);
      final boundedEvidence = evidenceStr.length > 4000
          ? evidenceStr.substring(0, 4000)
          : evidenceStr;
      final snapshotStr = jsonEncode({
        'totalSkus': products.length,
        'matchingRows': relevantProducts,
      });

      final criticSystemPrompt =
          'You are Sai\'s Metacognitive Verification Critic. '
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

      String rawJson = '';
      if (useGroq) {
        final groqBody = jsonEncode({
          'model': _fastGroqCriticModel,
          'messages': [
            {'role': 'system', 'content': criticSystemPrompt},
            {'role': 'user', 'content': criticUserPrompt},
          ],
          'response_format': {'type': 'json_object'},
          'max_tokens': 512,
        });
        final res = await _postGroq(
          groqBody,
          timeoutSeconds: 8,
          modelOverride: _fastGroqCriticModel,
        );
        if (res == null || res.statusCode != 200) {
          return {
            'reply': draftReply,
            'isVerified': false,
            'selfCorrected': false,
          };
        }
        final data = jsonDecode(res.body);
        rawJson = _stripThinkTags(
          data['choices']?[0]?['message']?['content']?.toString() ?? '',
        );
      } else {
        final criticBody = jsonEncode({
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
        });

        final res = await _postGemini(
          criticBody,
          timeoutSeconds: 8,
          modelOverride: _fastLiteModel,
        );
        if (res == null || res.statusCode != 200) {
          return {
            'reply': draftReply,
            'isVerified': false,
            'selfCorrected': false,
          };
        }
        final data = jsonDecode(res.body);
        final parts = data['candidates']?[0]?['content']?['parts'] as List?;
        rawJson = parts != null && parts.isNotEmpty
            ? (parts[0]['text']?.toString() ?? '')
            : '';
      }
      if (rawJson.trim().isEmpty) {
        return {
          'reply': draftReply,
          'isVerified': false,
          'selfCorrected': false,
        };
      }

      final verdict = jsonDecode(rawJson) as Map<String, dynamic>;
      final isAccurate = verdict['is_accurate'] == true;
      final corrected = (verdict['corrected_reply'] ?? '').toString().trim();
      final issues =
          (verdict['issues'] as List?)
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

      return {
        'reply': draftReply,
        'isVerified': isAccurate,
        'selfCorrected': false,
      };
    } catch (e) {
      debugPrint('Metacognitive verification skipped: $e');
      return {'reply': draftReply, 'isVerified': false, 'selfCorrected': false};
    }
  }

  // -------------------------------------------------------------
  // Local Conversational Fallback Engine for Sai
  // -------------------------------------------------------------

  AiChatMessage _runLocalSai(String userText, {Uint8List? imageBytes}) {
    final clean = userText.toLowerCase().trim();
    final products = GoogleSheetsService().cachedProducts;

    // 1. Check for Pending Confirmation
    final isConfirming =
        clean == 'confirm' ||
        clean == 'yes' ||
        clean.contains('confirm & log') ||
        clean == 'proceed' ||
        clean == 'log it' ||
        clean == 'go ahead' ||
        clean == 'commit' ||
        clean == 'do it';
    if (isConfirming &&
        conversationState.awaitingConfirmation &&
        conversationState.productName != null &&
        conversationState.batchId != null &&
        conversationState.quantity != null) {
      final pName = conversationState.productName!;
      final bId = conversationState.batchId!;
      final qty = conversationState.quantity!;
      final notes =
          conversationState.operatorNotes ?? 'Logged via Sai Conversational AI';
      clearOperationalMemory();

      // Trigger actual deduction in GoogleSheetsService (batchId, productName, quantityDeducted only)
      GoogleSheetsService().recordDeduction(
        batchId: bId,
        productName: pName,
        quantityDeducted: qty,
        operatorNotes: notes,
      );

      final hasAppsScript = GoogleSheetsService().hasScriptUrl;
      final syncNote = hasAppsScript
          ? 'Transaction logged directly to Google Sheet via Apps Script Web App.'
          : 'Transaction verified and safely queued in local offline ledger.';

      return AiChatMessage(
        id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
        text:
            'Done — $qty labels deducted from batch $bId for **$pName**.\n\n$syncNote',
        isUser: false,
        sources: const [
          AiSource(
            title: 'Google Sheets Deductions Log',
            type: 'sheet',
            reference: 'Tab: Batch Deduction Log (GID 975697915)',
            snippet: 'Appended deduction row and recalculated running SKU inventory balance.',
          ),
        ],
      );
    }

    // 2. Cancellation
    final cancelWords = [
      'cancel',
      'abort',
      'stop',
      'nevermind',
      "no don't",
      "don't deduct",
      "do not deduct",
    ];
    if (cancelWords.any((w) => clean.contains(w))) {
      if (conversationState.productName != null ||
          conversationState.batchId != null ||
          conversationState.quantity != null ||
          conversationState.activeIntent == 'label_deduction') {
        final prod = conversationState.productName ?? 'the items';
        clearOperationalMemory();
        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text: 'Understood — I\'ve cancelled the pending deduction for $prod.',
          isUser: false,
        );
      }
    }

    // 3. Stock Level Questions / Read-Only Queries
    final isStockQuery =
        clean.contains('how many') ||
        clean.contains('how much') ||
        clean.contains('balance') ||
        clean.contains('current stock') ||
        clean.contains('stock of') ||
        clean.contains('inventory of');
    if (isStockQuery) {
      final matched = findMatchingProduct(userText);
      if (matched != null) {
        final stock = checkStock(matched.productName);
        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text:
              '**${stock['productName']}** currently has **${stock['currentStock']} units** remaining in the latest inventory record (${stock['stockStatus']}).',
          isUser: false,
          isLocalFallback: true,
          toolName: 'check_stock',
          toolArgs: {'sku_query': matched.productName},
          toolResult: stock,
        );
      }
    }

    // 4. Shortages & Radar
    if (clean.contains('shortage') ||
        clean.contains('critical') ||
        clean.contains('low stock')) {
      final shortages = listCriticalShortages();
      final items = (shortages['criticalItems'] as List<dynamic>?) ?? [];
      final lines = [
        'Here are the products currently below safe stock thresholds:',
      ];
      for (final item in items.take(5)) {
        if (item is Map) {
          lines.add(
            '• **${item['productName']}**: ${item['currentStock']} remaining (${item['status']})',
          );
        }
      }
      return AiChatMessage(
        id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
        text: lines.join('\n'),
        isUser: false,
        toolName: 'list_critical_shortages',
        toolResult: shortages,
      );
    }

    // 5. Deduction Flow & Multi-Turn Slot Merging
    final deductTriggerWords = [
      'deduct',
      'pull',
      'issue',
      'record deduction',
      'dispatch',
      'want to deduct',
      'need to deduct',
      'take out',
      'log deduction',
    ];
    final hasDeductTrigger = deductTriggerWords.any(
      (w) => RegExp(r'\b' + RegExp.escape(w) + r'\b').hasMatch(clean),
    );
    final isDeductFlow =
        hasDeductTrigger ||
        (conversationState.activeIntent == 'label_deduction');

    if (isDeductFlow) {
      conversationState.activeIntent = 'label_deduction';
      conversationState.pendingAction = 'collect_deduction_details';

      // 1. Slot: Product Name
      ProductItem? matchedProd = findMatchingProduct(userText);
      if (matchedProd == null) {
        for (final p in products) {
          if (clean.contains(p.productName.toLowerCase())) {
            matchedProd = p;
            break;
          }
        }
      }
      if (matchedProd != null) {
        conversationState.productName = matchedProd.productName;
      }

      // 2. Slot: Batch ID
      final explicitBatch = RegExp(
        r'\b(?:batch|lot|id)\s*[:#\-]?\s*([A-Za-z0-9\-]+)',
        caseSensitive: false,
      ).firstMatch(userText);
      String? foundBatch;
      if (explicitBatch != null) {
        foundBatch = explicitBatch.group(1)!.toUpperCase();
      } else {
        final batchMatches = RegExp(
          r'\b([A-Za-z]{1,4}\s*[-–]\s*\d{3,5}|\b[A-Za-z]\d{2}\s*[-–]\s*\d{4})\b',
        ).allMatches(userText);
        for (final m in batchMatches) {
          final cand = m.group(1)!.trim().toUpperCase();
          if (conversationState.productName != null &&
              conversationState.productName!.toUpperCase().contains(cand)) {
            continue;
          }
          foundBatch = cand;
          break;
        }
        if (foundBatch == null &&
            conversationState.batchId == null &&
            (conversationState.awaitingField == 'product_batch_quantity' ||
                conversationState.awaitingField == 'batch_and_quantity' ||
                conversationState.awaitingField == 'batch' ||
                conversationState.awaitingField == null)) {
          final stripped = userText.trim();
          const actionWords = [
            'deduct',
            'pull',
            'issue',
            'record',
            'dispatch',
            'want',
            'need',
            'labels',
            'units',
            'bottles',
            'boxes',
          ];
          if (stripped.length <= 20 &&
              RegExp(r'^[A-Za-z]{1,4}\s*[-–]?\s*\d{3,5}$').hasMatch(stripped) &&
              matchedProd == null &&
              !actionWords.any((w) => stripped.toLowerCase().contains(w))) {
            foundBatch = stripped.toUpperCase();
          }
        }
      }

      if (foundBatch != null) {
        conversationState.batchId = foundBatch;
      }

      // 3. Slot: Quantity
      final textWithoutVols = userText.replaceAll(
        RegExp(r'\b\d+\s*(?:ml|l|mg|gm|g)\b', caseSensitive: false),
        '',
      );
      var textForQty = textWithoutVols;
      final activeBatch = foundBatch ?? conversationState.batchId;
      if (activeBatch != null) {
        textForQty = textForQty.replaceAll(activeBatch, '');
        final cleanDigits = activeBatch.replaceAll(RegExp(r'[^0-9]'), '');
        if (cleanDigits.isNotEmpty) {
          textForQty = textForQty.replaceAll(
            RegExp(r'\b' + cleanDigits + r'\b'),
            '',
          );
        }
      }
      if (conversationState.productName != null) {
        textForQty = textForQty.replaceAll(conversationState.productName!, '');
      }

      final qtyMatch = RegExp(
        r'\b(\d+)\s*(?:units?|labels?|bottles?|boxes?|nos?|pieces?|qty)?\b',
        caseSensitive: false,
      ).firstMatch(textForQty);
      if (qtyMatch != null && (int.tryParse(qtyMatch.group(1)!) ?? 0) > 0) {
        conversationState.quantity = int.parse(qtyMatch.group(1)!);
      } else if (conversationState.quantity == null &&
          (conversationState.awaitingField == 'quantity' ||
              conversationState.awaitingField == 'product_and_quantity' ||
              conversationState.awaitingField == 'batch_and_quantity')) {
        final bareNum = RegExp(r'^\s*(\d+)\s*$').firstMatch(userText);
        if (bareNum != null && foundBatch == null) {
          conversationState.quantity = int.parse(bareNum.group(1)!);
        }
      }

      // 4. Formulate response based on missing fields
      if (conversationState.productName == null &&
          conversationState.batchId == null &&
          conversationState.quantity == null) {
        final alreadyPrompted =
            conversationState.awaitingField == 'product_batch_quantity';
        conversationState.awaitingField = 'product_batch_quantity';
        _saveConversationState();

        if (alreadyPrompted && !hasDeductTrigger) {
          final families = products
              .map((p) => p.productName.split(RegExp(r'[\s\-]+')).first)
              .toSet()
              .take(10)
              .join(', ');
          return AiChatMessage(
            id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
            text:
                'I couldn\'t find a product matching **"${userText.trim()}"** in the ${products.length} tracked SKUs.\n\n'
                'Available product prefixes include: **$families**.\n'
                'Please share an exact SKU name (e.g. `FM - 250 mL`), or say **cancel** to exit deduction mode.',
            isUser: false,
          );
        }

        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text: 'Which product, batch, and quantity would you like to deduct?',
          isUser: false,
        );
      }

      if (conversationState.batchId != null &&
          conversationState.productName == null &&
          conversationState.quantity == null) {
        conversationState.awaitingField = 'product_and_quantity';
        _saveConversationState();
        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text:
              'I\'ve got batch ${conversationState.batchId}. Which product and how many labels should I deduct?',
          isUser: false,
        );
      }

      if (conversationState.productName != null &&
          conversationState.batchId == null &&
          conversationState.quantity == null) {
        conversationState.awaitingField = 'batch_and_quantity';
        _saveConversationState();
        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text:
              'I\'ve got ${conversationState.productName}. Which batch ID and how many labels should I deduct?',
          isUser: false,
        );
      }

      if (conversationState.quantity != null &&
          conversationState.productName == null &&
          conversationState.batchId == null) {
        conversationState.awaitingField = 'product_and_batch';
        _saveConversationState();
        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text:
              'Which product and batch should I deduct the ${conversationState.quantity} labels from?',
          isUser: false,
        );
      }

      if (conversationState.productName != null &&
          conversationState.batchId != null &&
          conversationState.quantity == null) {
        conversationState.awaitingField = 'quantity';
        _saveConversationState();
        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text:
              'How many labels should I deduct from ${conversationState.productName}, batch ${conversationState.batchId}?',
          isUser: false,
        );
      }

      if (conversationState.productName != null &&
          conversationState.quantity != null &&
          conversationState.batchId == null) {
        conversationState.awaitingField = 'batch';
        _saveConversationState();
        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text:
              'To record a deduction for **${conversationState.productName}**, regulatory standards require a Batch ID. Which batch number is on the carton or labels (e.g. `FM-2604`, `AZ-2505`)?',
          isUser: false,
        );
      }

      if (conversationState.batchId != null &&
          conversationState.quantity != null &&
          conversationState.productName == null) {
        conversationState.awaitingField = 'product';
        _saveConversationState();
        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text:
              'I have batch ${conversationState.batchId} and quantity ${conversationState.quantity}. Which product should I deduct these labels for?',
          isUser: false,
        );
      }

      // All 3 fields are present -> Validate Authoritative Stock!
      if (conversationState.productName != null &&
          conversationState.batchId != null &&
          conversationState.quantity != null) {
        final stockRes = checkStock(conversationState.productName!);
        if (stockRes['found'] != true) {
          return AiChatMessage(
            id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
            text:
                'I could not verify "${conversationState.productName}" in the latest inventory sheet.',
            isUser: false,
          );
        }
        final available = (stockRes['currentStock'] as num?)?.toInt() ?? 0;
        final qty = conversationState.quantity!;
        if (qty <= 0) {
          return AiChatMessage(
            id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
            text: 'The deduction quantity must be greater than zero.',
            isUser: false,
          );
        }
        if (qty > available) {
          return AiChatMessage(
            id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
            text:
                'Insufficient stock: requested $qty labels, but only $available units remain in inventory for **${conversationState.productName}**.',
            isUser: false,
          );
        }

        // Arm state for confirmation
        final token =
            'CONF-${(DateTime.now().millisecondsSinceEpoch ~/ 1000) % 1000000}';
        conversationState.pendingAction = 'awaiting_confirmation';
        conversationState.awaitingField = null;
        conversationState.awaitingConfirmation = true;
        conversationState.confirmationToken = token;
        conversationState.idempotencyKey =
            'idemp_${conversationState.batchId}_${qty}_${DateTime.now().millisecondsSinceEpoch}';
        _saveConversationState();

        final card = prepareDeduction(
          productName: conversationState.productName!,
          batchId: conversationState.batchId!,
          quantity: qty,
        );

        return AiChatMessage(
          id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
          text:
              'I found batch `${conversationState.batchId}` for **${conversationState.productName}**. There are $available labels in stock.\n\n'
              '• Deducting: **$qty labels**\n\n'
              'Please confirm: deduct $qty labels from ${conversationState.productName}, batch ${conversationState.batchId}?',
          isUser: false,
          actionCard: card,
          toolName: 'prepare_deduction',
          toolArgs: {
            'product_name': conversationState.productName,
            'batch_id': conversationState.batchId,
            'quantity': qty,
          },
          toolResult: card,
        );
      }
    }

    // 6. Conversational Inquiries & Greetings
    if (clean.contains('hello') ||
        clean.contains('hi') ||
        clean.contains('hey')) {
      return AiChatMessage(
        id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
        text: 'Hi! I\'m Sai, your inventory assistant. Ask me to check stock levels, review shortages, or deduct labels by text, batch slip, or photo. How can I help you today?',
        isUser: false,
      );
    }

    return AiChatMessage(
      id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
      text: 'I\'m here to help with your inventory. You can ask about stock balances for any of our 101 pharmaceutical lines or request a label deduction.',
      isUser: false,
    );
  }
}
