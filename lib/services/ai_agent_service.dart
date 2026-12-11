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

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'arguments': arguments,
    'result': result,
    'status': status,
    'executionMs': executionMs,
  };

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

  static const String _prefKeyGeminiKey = 'gemini_api_key';
  static const String _prefKeyGeminiModel = 'gemini_model_name';
  static const String _prefKeyWorkingModel = 'sai_working_gemini_model';
  static const String _prefKeyChatHistory = 'sai_chat_history_v2';
  static const String _prefKeyUserMemories = 'sai_user_memories_v2';
  static const String _prefKeyConversationState = 'sai_conversation_state_v2';

  static const String _defaultApiKey =
      String.fromEnvironment('GEMINI_API_KEY', defaultValue: '');
  static const String _defaultModel = 'gemini-4-hydrogen';

  SharedPreferences? _prefsInstance;
  Future<SharedPreferences> get _prefs async =>
      _prefsInstance ??= await SharedPreferences.getInstance();

  final http.Client _httpClient = http.Client();
  String _apiKey = _defaultApiKey;
  String _model = _defaultModel;
  String? _workingModel;
  String? _lastApiError;
  bool _initialized = false;

  // Layer 1: Conversation Memory (Active message list, persistent across sessions)
  final List<AiChatMessage> _messages = [];
  List<AiChatMessage> get messages => List.unmodifiable(_messages);

  // Layer 2: Persistent User Memory
  final Map<String, Map<String, dynamic>> _userMemories = {};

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

  String get apiKey => _apiKey;
  String get model => _model;
  bool get hasApiKey => _apiKey.trim().isNotEmpty;

  // -------------------------------------------------------------
  // Initialization & Memory Persistence
  // -------------------------------------------------------------

  Future<void> init() async {
    if (_initialized) return;
    try {
      final p = await _prefs;

      // 1. Load API Key & Model
      final savedKey = p.getString(_prefKeyGeminiKey);
      if (savedKey != null && savedKey.isNotEmpty) {
        _apiKey = savedKey;
      }
      final savedModel = p.getString(_prefKeyGeminiModel);
      if (savedModel != null &&
          savedModel.isNotEmpty &&
          !savedModel.contains('1.5') &&
          !savedModel.contains('2.0') &&
          savedModel != 'gemini-3.8-flash' &&
          savedModel != 'gemini-3.7-flash') {
        _model = savedModel;
      } else {
        _model = _defaultModel;
        await p.setString(_prefKeyGeminiModel, _defaultModel);
      }
      final savedWorkingModel = p.getString(_prefKeyWorkingModel);
      if (savedWorkingModel != null &&
          savedWorkingModel.isNotEmpty &&
          savedWorkingModel != 'gemini-3.8-flash' &&
          savedWorkingModel != 'gemini-3.7-flash') {
        _workingModel = savedWorkingModel;
      }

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

  Future<void> saveApiKey(String key) async {
    _apiKey = key.trim();
    try {
      final p = await _prefs;
      await p.setString(_prefKeyGeminiKey, _apiKey);
    } catch (_) {}
  }

  Future<void> saveModel(String modelName) async {
    _model = modelName.trim();
    try {
      final p = await _prefs;
      await p.setString(_prefKeyGeminiModel, _model);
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
      final prefixM = RegExp(r'^([A-Za-z0-9]{2,5})\s*[-–/]').firstMatch(cleanBatch);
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
        final avail = runningStock[officialName] ?? (prep['currentStock'] as int);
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
      default:
        return {'error': 'Unknown tool: $toolName'};
    }
  }

  // -------------------------------------------------------------
  // Live Connectivity Diagnostic Test (Sheets, LLM, Apps Script)
  // -------------------------------------------------------------

  Future<Map<String, dynamic>> testConnectivity() async {
    final report = <String, dynamic>{
      'sheets_tracker': {'status': 'unknown'},
      'sheets_deductions': {'status': 'unknown'},
      'gemini_llm': {'status': 'unknown'},
      'apps_script': {'status': 'unknown'},
    };

    // 1. Test Google Sheets Tracker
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

    // 2. Test Google Sheets Deductions Log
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
      report['sheets_deductions'] = {'status': 'error', 'error': e.toString()};
    }

    // 3. Test Gemini LLM
    if (hasApiKey) {
      try {
        final t0 = DateTime.now().millisecondsSinceEpoch;
        final resp = await _postGemini(
          jsonEncode({
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': 'ping'},
                ],
              },
            ],
          }),
          timeoutSeconds: 10,
        );
        final latency = DateTime.now().millisecondsSinceEpoch - t0;
        if (resp != null && resp.statusCode == 200) {
          report['gemini_llm'] = {
            'status': 'connected',
            'model': _workingModel ?? _model,
            'latency_ms': latency,
          };
        } else {
          report['gemini_llm'] = {
            'status': 'error',
            'message': _lastApiError ?? 'Gemini endpoint unreachable',
          };
        }
      } catch (e) {
        report['gemini_llm'] = {'status': 'error', 'error': e.toString()};
      }
    } else {
      report['gemini_llm'] = {
        'status': 'disabled',
        'message': 'No API key configured',
      };
    }

    // 4. Test Apps Script
    final scriptUrl = GoogleSheetsService().appsScriptUrl;
    if (scriptUrl.isNotEmpty) {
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
    } else {
      report['apps_script'] = {
        'status': 'offline_ledger',
        'message': 'No Apps Script URL configured. Deductions queue safely in local offline ledger.',
      };
    }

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
          ? 'Connected (${llm['model']}, ${llm['latency_ms']}ms)'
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
            '• **Gemini LLM**: $llmStr\n'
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

    // 0. Instant local fast-path (<5ms) for deterministic greetings, stock lookups & shortages
    if (!hasImage &&
        !isVoice &&
        conversationState.activeIntent == null &&
        _canAnswerLocallyFast(cleanLower, userText)) {
      final fastReply = _runLocalSai(userText);
      _messages.add(fastReply);
      _saveChatHistory();
      return fastReply;
    }

    // Start live sheet catalog refresh in parallel with Vision OCR so we don't block 1-4s upfront
    final Future<List<ProductItem>>? catalogRefreshFuture = hasImage
        ? GoogleSheetsService()
              .fetchProducts(forceRefresh: true)
              .timeout(const Duration(seconds: 3))
              .catchError((_) => GoogleSheetsService().cachedProducts)
        : null;

    // 1. Try Gemini API for non-deduction questions, vision slip extraction, and general conversation
    if (hasApiKey) {
      try {
        final geminiResponse = await _callGeminiApi(
          userText,
          imageBytes: imageBytes,
          mimeType: resolvedMimeType,
          pendingCatalogRefresh: catalogRefreshFuture,
        );
        if (geminiResponse != null) {
          _messages.add(geminiResponse);
          _saveChatHistory();
          return geminiResponse;
        }
      } catch (e) {
        _lastApiError = _sanitizeApiError(e.toString());
        debugPrint(
          'Gemini API call failed: $e, checking fallback policy',
        );
      }
    }

    // Never silently ignore an uploaded slip photo by dropping into text-only slot prompts
    if (hasImage) {
      final errDetail = !hasApiKey
          ? 'No AI Studio API key is configured.'
          : (_lastApiError ?? 'AI Vision could not parse this slip image.');
      final errorMsg = AiChatMessage(
        id: 'sai_${DateTime.now().millisecondsSinceEpoch}',
        text:
            'Could not read the uploaded deduction slip photo ($errDetail).\n\n'
            'Please check your AI Studio API key in **Settings -> Sai AI Assistant** (or ensure internet connectivity) and re-send the slip photo.',
        isUser: false,
        isError: true,
        isLocalFallback: true,
      );
      _messages.add(errorMsg);
      _saveChatHistory();
      return errorMsg;
    }

    // 2. High-Fidelity Local Sai Conversational Fallback (text-only)
    final localResponse = _runLocalSai(userText);
    _messages.add(localResponse);
    _saveChatHistory();
    return localResponse;
  }

  bool _canAnswerLocallyFast(String cleanLower, String rawText) {
    if (cleanLower == 'hi' ||
        cleanLower == 'hello' ||
        cleanLower == 'hey' ||
        cleanLower == 'hii') {
      return true;
    }
    if (cleanLower.contains('shortage') ||
        cleanLower.contains('critical') ||
        cleanLower.contains('low stock')) {
      return true;
    }
    final isStockQuery =
        cleanLower.contains('how many') ||
        cleanLower.contains('how much') ||
        cleanLower.contains('balance') ||
        cleanLower.contains('current stock') ||
        cleanLower.contains('stock of') ||
        cleanLower.contains('inventory of');
    if (isStockQuery && findMatchingProduct(rawText) != null) {
      return true;
    }
    return false;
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
      r'\b(?:remember\s+that\s+my|remember\s+my|my)\s+([\w\s]+?)\s+(?:is|are|=|:)\s+([^\n]+)',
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
  }) async {
    _lastApiError = null;
    final candidateModels = <String>{
      ?_workingModel,
      _model,
      'gemini-4-hydrogen',
      'gemini-3.5-flash',
      'gemini-3.5-flash-lite',
      'gemini-4-argon',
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
          if (_workingModel != candidate) {
            _workingModel = candidate;
            _prefs.then((p) => p.setString(_prefKeyWorkingModel, candidate));
          }
          _lastApiError = null;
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
        _lastApiError = _sanitizeApiError(apiMsg);
        // Auth or bad-key error will fail identically on every model — fail fast
        if (r.statusCode == 401 || r.statusCode == 403) {
          return null;
        }
      } catch (e) {
        _lastApiError = _sanitizeApiError(e.toString());
      }
    }
    return null;
  }

  String _sanitizeApiError(String raw) {
    if (_apiKey.isEmpty) return raw;
    return raw.replaceAll(_apiKey, '[REDACTED]');
  }

  Future<AiChatMessage?> _callGeminiApi(
    String userPrompt, {
    Uint8List? imageBytes,
    String mimeType = 'image/jpeg',
    Future<List<ProductItem>>? pendingCatalogRefresh,
  }) async {
    final hasImage = imageBytes != null && imageBytes.isNotEmpty;

    final memoryLines = _userMemories.values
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

    final systemInstruction = {
      'parts': [
        {
          'text':
              '${SaiSkills.buildDomainContext()}'
              '$memoryBlock'
              '$stateBlock\n'
              'RESPONSE STYLE: Be concise, natural, fast, and directly helpful. '
              'Use bold product names and bullet points for clarity.',
        },
      ],
    };

    final List<Map<String, dynamic>> contents = [];

    // Include up to last 6 turns (with compact tool-call summaries) for fast inference
    final recentHistory = _messages.length > 6
        ? _messages.sublist(_messages.length - 6)
        : _messages;
    for (final m in recentHistory) {
      if (identical(m, _messages.last)) continue;
      final toolSummaryRaw = m.toolCalls.isNotEmpty
          ? ' [Tools: ${m.toolCalls.map((t) => '${t.name}(${jsonEncode(t.arguments)})').join(', ')}]'
          : '';
      final toolSummary = toolSummaryRaw.length > 160
          ? '${toolSummaryRaw.substring(0, 160)}...]'
          : toolSummaryRaw;
      final text = '${m.text}$toolSummary'.trim();
      if (text.isEmpty) continue;
      contents.add({
        'role': m.isUser ? 'user' : 'model',
        'parts': [
          {'text': text},
        ],
      });
    }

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
    userParts.add({'text': promptText});
    contents.add({'role': 'user', 'parts': userParts});

    String textReply = '';
    Map<String, dynamic>? executedActionCard;
    List<Map<String, dynamic>>? executedActionCards;
    final List<AiToolCall> calls = [];

    // Multi-turn tool-calling loop (up to 5 rounds) so Gemini reasons over real tool outputs
    int batchValidCount = 0;
    int batchFlaggedCount = 0;

    for (var round = 0; round < 5; round++) {
      final requestBody = jsonEncode({
        'contents': contents,
        'tools': [
          {'function_declarations': SaiSkills.toolDeclarations},
        ],
        'system_instruction': systemInstruction,
      });

      final res = await _postGemini(
        requestBody,
        timeoutSeconds: hasImage ? 30 : 18,
      );
      if (res == null || res.statusCode != 200) {
        return round == 0
            ? null
            : breakLoopMessage(
                textReply,
                calls,
                executedActionCard,
                executedActionCards,
              );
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

          if (name == 'prepare_deduction' && toolResult['readyToLog'] == true) {
            executedActionCard = toolResult;
          } else if (name == 'prepare_batch_deductions' &&
              toolResult['readyToLogBatch'] == true) {
            executedActionCards = (toolResult['items'] as List<dynamic>)
                .cast<Map<String, dynamic>>();
            batchValidCount = (toolResult['validCount'] as int?) ?? 0;
            batchFlaggedCount = (toolResult['flaggedCount'] as int?) ?? 0;
          }

          functionResponses.add({
            'functionResponse': {
              'name': name,
              'response': {'result': toolResult},
            },
          });
        }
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

    return breakLoopMessage(
      textReply,
      calls,
      executedActionCard,
      executedActionCards,
    );
  }

  AiChatMessage breakLoopMessage(
    String textReply,
    List<AiToolCall> calls,
    Map<String, dynamic>? executedActionCard,
    List<Map<String, dynamic>>? executedActionCards,
  ) {
    return AiChatMessage(
      id: 'asst_${DateTime.now().millisecondsSinceEpoch}',
      text: textReply.trim().isNotEmpty ? textReply.trim() : 'Done.',
      isUser: false,
      toolCalls: calls,
      actionCard: executedActionCard,
      actionCards: executedActionCards,
    );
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
