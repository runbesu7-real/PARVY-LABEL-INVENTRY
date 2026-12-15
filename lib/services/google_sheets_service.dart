import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/deduction_entry.dart';
import '../models/product_model.dart';
import 'catalog_matcher.dart';

class GoogleSheetsService {
  static const String spreadsheetId = '1PsnSG2QzWWaBf8V7nYXviUGqhH4crNPCNlk15m5hfFU';
  static const String trackerGid = '0';
  static const String deductionGid = '975697915';
  static const String sheetUrl =
      'https://docs.google.com/spreadsheets/d/$spreadsheetId/edit?gid=$trackerGid#gid=$trackerGid';
  static const String masterCsvUrl =
      'https://docs.google.com/spreadsheets/d/$spreadsheetId/export?format=csv&gid=$trackerGid';
  static const String deductionCsvUrl =
      'https://docs.google.com/spreadsheets/d/$spreadsheetId/export?format=csv&gid=$deductionGid';

  static const String _prefKeyScriptUrl = 'apps_script_url';
  static const String _prefKeyLocalEntries = 'local_deduction_entries';
  static const String _prefKeyProducts = 'cached_products_list';

  static final GoogleSheetsService _instance = GoogleSheetsService._internal();
  factory GoogleSheetsService() => _instance;
  GoogleSheetsService._internal();

  final http.Client _httpClient = http.Client();
  String _appsScriptUrl = '';
  List<ProductItem> _cachedProducts = [];
  List<DeductionEntry> _localEntries = [];
  DateTime? _lastProductsSyncAt;
  DateTime? _lastProductsAttemptAt;
  int _fetchGeneration = 0;
  Future<List<ProductItem>>? _inflightProductsFetch;
  Future<void>? _initFuture;
  String? _lastNetworkError;

  static const Duration _productsTtl = Duration(seconds: 60);
  static const Duration _retryCooldown = Duration(seconds: 20);

  final ValueNotifier<SheetConnectionState> connectionNotifier =
      ValueNotifier<SheetConnectionState>(
    const SheetConnectionState(
      status: SheetConnectionStatus.checking,
      message: 'Checking Google Sheet connection...',
    ),
  );

  final ValueNotifier<int> pendingCountNotifier = ValueNotifier<int>(0);

  String get appsScriptUrl => _appsScriptUrl;
  bool get hasScriptUrl => _appsScriptUrl.trim().isNotEmpty;
  List<ProductItem> get cachedProducts =>
      _cachedProducts.isNotEmpty ? _cachedProducts : ProductItem.defaultProducts;
  List<DeductionEntry> get cachedEntries => List.unmodifiable(_localEntries);
  int get pendingSyncCount => pendingCountNotifier.value;

  SharedPreferences? _prefsInstance;
  Future<SharedPreferences> get _prefs async =>
      _prefsInstance ??= await SharedPreferences.getInstance();

  /// Idempotent startup loader. Safe to await repeatedly.
  Future<void> init() => _initFuture ??= _performInit();

  Future<void> _performInit() async {
    try {
      final p = await _prefs;
      final prefUrl = p.getString(_prefKeyScriptUrl);
      if (prefUrl != null && prefUrl.isNotEmpty) {
        _appsScriptUrl = prefUrl;
      }

      final productsJson = p.getString(_prefKeyProducts);
      if (productsJson != null && productsJson.isNotEmpty) {
        final list = jsonDecode(productsJson) as List<dynamic>;
        if (list.isNotEmpty) {
          _cachedProducts = list.map((e) => ProductItem.fromJson(e)).toList();
        }
      }

      final entriesJson = p.getString(_prefKeyLocalEntries);
      if (entriesJson != null && entriesJson.isNotEmpty) {
        final list = jsonDecode(entriesJson) as List<dynamic>;
        _localEntries = list.map((e) => DeductionEntry.fromJson(e)).toList();
      }
    } catch (e) {
      debugPrint('Preferences init notice: $e');
    }

    if (_cachedProducts.isEmpty) {
      _cachedProducts = ProductItem.defaultProducts;
      await _saveProductsCache();
    }
    _syncPendingCount();

    checkSheetConnection().catchError((_) => connectionNotifier.value);
    fetchProducts(forceRefresh: true).catchError((e) {
      debugPrint('Background fetchProducts error: $e');
      return cachedProducts;
    });
  }

  void _syncPendingCount() {
    pendingCountNotifier.value = _localEntries.where((e) => !e.isSynced).length;
  }

  Future<void> _saveProductsCache() async {
    if (_cachedProducts.isEmpty) return;
    try {
      final p = await _prefs;
      await p.setString(
        _prefKeyProducts,
        jsonEncode(_cachedProducts.map((item) => item.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('Error saving products cache: $e');
    }
  }

  Future<void> _saveLocalEntries() async {
    _syncPendingCount();
    try {
      final p = await _prefs;
      await p.setString(
        _prefKeyLocalEntries,
        jsonEncode(_localEntries.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('Error saving local entries: $e');
    }
  }

  /// Checks whether the Google Sheet Apps Script endpoint is configured and reachable.
  Future<SheetConnectionState> checkSheetConnection() async {
    await init();
    if (!hasScriptUrl) {
      final state = const SheetConnectionState(
        status: SheetConnectionStatus.notConfigured,
        message: 'Google Sheet is not connected. Configure your Apps Script URL.',
      );
      connectionNotifier.value = state;
      return state;
    }

    connectionNotifier.value = const SheetConnectionState(
      status: SheetConnectionStatus.checking,
      message: 'Checking Google Sheet connection...',
    );

    final result = await testAppsScriptConnection(_appsScriptUrl);
    final isOk = result['success'] == true;
    final state = SheetConnectionState(
      status: isOk
          ? SheetConnectionStatus.connected
          : SheetConnectionStatus.disconnected,
      message: result['message']?.toString() ??
          (isOk ? 'Connected to Google Sheet' : 'Unable to reach Google Sheet'),
    );
    connectionNotifier.value = state;
    return state;
  }

  Future<void> saveAppsScriptUrl(String url) async {
    await init();
    _appsScriptUrl = url.trim();
    _fetchGeneration++;
    _lastProductsSyncAt = null;
    _lastProductsAttemptAt = null;
    try {
      final p = await _prefs;
      await p.setString(_prefKeyScriptUrl, _appsScriptUrl);
    } catch (e) {
      debugPrint('Error saving script URL: $e');
    }
    if (!hasScriptUrl) {
      connectionNotifier.value = const SheetConnectionState(
        status: SheetConnectionStatus.notConfigured,
        message: 'Google Sheet is not connected. Configure your Apps Script URL.',
      );
    }
  }

  /// Explicitly tests the Google Apps Script Web App URL.
  Future<Map<String, dynamic>> testAppsScriptConnection(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return {'success': false, 'message': 'Please enter a URL'};
    }
    if (!trimmed.startsWith('https://script.google.com/macros/s/')) {
      return {
        'success': false,
        'message': 'URL must start with https://script.google.com/macros/s/...'
      };
    }
    if (!trimmed.endsWith('/exec')) {
      return {
        'success': false,
        'message': 'URL must end with /exec (do not use /edit or /dev)'
      };
    }

    try {
      final uri = Uri.parse(trimmed).replace(queryParameters: {'action': 'test'});
      final response = await _httpClient.get(uri).timeout(const Duration(seconds: 10));

      final authError = _checkAuthGate(response);
      if (authError != null) {
        connectionNotifier.value = SheetConnectionState(
          status: SheetConnectionStatus.disconnected,
          message: authError,
        );
        return {'success': false, 'message': authError};
      }

      if (response.statusCode >= 200 && response.statusCode < 400) {
        final decoded = _decodeScriptJson(response.body);
        if (decoded == null) {
          const msg = 'Unexpected non-JSON response from Web App endpoint';
          connectionNotifier.value = const SheetConnectionState(
            status: SheetConnectionStatus.disconnected,
            message: msg,
          );
          return {'success': false, 'message': msg};
        }
        if (decoded['status'] == 'success') {
          final msg = decoded['message']?.toString() ?? 'Connected to Google Sheets!';
          connectionNotifier.value = SheetConnectionState(
            status: SheetConnectionStatus.connected,
            message: msg,
          );
          return {'success': true, 'message': msg};
        }
        final msg = 'Script error: ${decoded['message'] ?? response.body}';
        connectionNotifier.value = SheetConnectionState(
          status: SheetConnectionStatus.disconnected,
          message: msg,
        );
        return {'success': false, 'message': msg};
      }

      final msg = 'Server returned HTTP ${response.statusCode}';
      connectionNotifier.value = SheetConnectionState(
        status: SheetConnectionStatus.disconnected,
        message: msg,
      );
      return {'success': false, 'message': msg};
    } catch (e) {
      final msg = 'Network error: $e';
      connectionNotifier.value = SheetConnectionState(
        status: SheetConnectionStatus.disconnected,
        message: msg,
      );
      return {'success': false, 'message': msg};
    }
  }

  /// Fetches products from Google Sheet CSV or Apps Script API (stale-while-revalidate).
  Future<List<ProductItem>> fetchProducts({bool forceRefresh = false}) async {
    await init();
    final now = DateTime.now();
    final isFresh = _lastProductsSyncAt != null &&
        now.difference(_lastProductsSyncAt!) < _productsTtl;
    final inCooldown = _lastProductsAttemptAt != null &&
        now.difference(_lastProductsAttemptAt!) < _retryCooldown;

    if (!forceRefresh && _cachedProducts.isNotEmpty) {
      if (!isFresh && !inCooldown) {
        _revalidateProductsInBackground();
      }
      return _cachedProducts;
    }

    if (!forceRefresh && _inflightProductsFetch != null) {
      return _inflightProductsFetch!;
    }

    final gen = forceRefresh ? ++_fetchGeneration : _fetchGeneration;
    final future = _fetchProductsInternal(gen);
    _inflightProductsFetch = future;
    try {
      return await future;
    } finally {
      if (identical(_inflightProductsFetch, future)) {
        _inflightProductsFetch = null;
      }
    }
  }

  Future<List<ProductItem>> _fetchProductsInternal(int generation) async {
    _lastProductsAttemptAt = DateTime.now();
    try {
      if (hasScriptUrl) {
        try {
          final uri =
              Uri.parse(_appsScriptUrl).replace(queryParameters: {'action': 'products'});
          final response = await _httpClient.get(uri).timeout(const Duration(seconds: 10));
          if (response.statusCode == 200) {
            final data = _decodeScriptJson(response.body);
            if (data != null && data['status'] == 'success' && data['products'] is List) {
              final list = (data['products'] as List)
                  .map((e) => ProductItem.fromJson(e))
                  .toList();
              if (list.isNotEmpty) {
                if (generation == _fetchGeneration) {
                  _cachedProducts = list;
                  _lastProductsSyncAt = DateTime.now();
                  await _saveProductsCache();
                }
                return _cachedProducts;
              }
            }
          }
        } catch (e) {
          debugPrint('Apps Script fetchProducts error: $e');
        }
      }

      final response =
          await _httpClient.get(Uri.parse(masterCsvUrl)).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final lines = const LineSplitter().convert(response.body);
        final parsed = _parseMasterTrackerCsv(lines);
        if (parsed.isNotEmpty) {
          if (generation == _fetchGeneration) {
            _cachedProducts = parsed;
            _lastProductsSyncAt = DateTime.now();
            await _saveProductsCache();
          }
          return _cachedProducts;
        }
      }
    } catch (e) {
      debugPrint('Error fetching products from Google Sheet: $e');
    }

    if (_cachedProducts.isEmpty) {
      _cachedProducts = ProductItem.defaultProducts;
      await _saveProductsCache();
    }
    return _cachedProducts;
  }

  void _revalidateProductsInBackground() {
    if (_inflightProductsFetch != null) return;
    Future.microtask(() async {
      try {
        final future = _fetchProductsInternal(_fetchGeneration);
        _inflightProductsFetch = future;
        await future;
      } catch (e) {
        debugPrint('Background product revalidation notice: $e');
      } finally {
        _inflightProductsFetch = null;
      }
    });
  }

  static int _parseSheetInt(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    return int.tryParse(cleaned) ?? 0;
  }

  List<ProductItem> _parseMasterTrackerCsv(List<String> lines) {
    final List<ProductItem> products = [];
    int startRow = -1;

    for (int i = 0; i < lines.length; i++) {
      if (lines[i].toLowerCase().contains('product name')) {
        startRow = i + 1;
        break;
      }
    }
    if (startRow == -1) return products;

    for (int i = startRow; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      final cols = _parseCsvRow(line);
      if (cols.length >= 5) {
        final offset = (cols[0].trim().isEmpty && cols.length > 5) ? 1 : 0;
        final name = cols[offset].trim();
        if (name.isNotEmpty && !name.toLowerCase().contains('product name')) {
          final startStock = _parseSheetInt(cols[offset + 1]);
          final deducted = _parseSheetInt(cols[offset + 2]);
          final current = _parseSheetInt(cols[offset + 3]);
          final status = cols.length > offset + 4 ? cols[offset + 4].trim() : '';
          final alert = cols.length > offset + 5 ? cols[offset + 5].trim() : '';

          if (status.isEmpty) {
            products.add(ProductItem.fromStock(
              productName: name,
              startingStock: startStock,
              totalDeducted: deducted,
              currentStock: current,
            ));
          } else {
            products.add(ProductItem(
              productName: name,
              startingStock: startStock,
              totalDeducted: deducted,
              currentStock: current,
              stockStatus: status,
              shortageAlert: alert.isNotEmpty ? alert : 'In Stock',
            ));
          }
        }
      }
    }
    return products;
  }

  /// Fetches deduction logs from Google Sheet CSV (with local unsynced entries first).
  Future<List<DeductionEntry>> fetchRecentDeductions() async {
    await init();
    final List<DeductionEntry> results = [];

    try {
      final response =
          await _httpClient.get(Uri.parse(deductionCsvUrl)).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final lines = const LineSplitter().convert(response.body);
        final parsed = _parseDeductionLogCsv(lines);

        results.addAll(_localEntries.where((e) => !e.isSynced));
        results.addAll(parsed);
        results.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return results;
      }
    } catch (e) {
      debugPrint('Error fetching deduction log CSV: $e');
    }

    results.addAll(_localEntries);
    results.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return results;
  }

  List<DeductionEntry> _parseDeductionLogCsv(List<String> lines) {
    final List<DeductionEntry> list = [];
    if (lines.length <= 1) return list;

    for (int i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      final cols = _parseCsvRow(line);
      if (cols.length >= 4) {
        final date = cols[0].trim();
        final batchId = cols[1].trim();
        final prodName = cols[2].trim();
        final qty = _parseSheetInt(cols[3]);
        final rem = cols.length > 4 ? cols[4].trim() : '';
        final notes = cols.length > 5 ? cols[5].trim() : '';

        if (batchId.isNotEmpty || prodName.isNotEmpty) {
          list.add(DeductionEntry(
            id: 'sheet_$i',
            date: date,
            batchId: batchId,
            productName: prodName,
            quantityDeducted: qty,
            remainingBalance: rem,
            operatorNotes: notes,
            isSynced: true,
          ));
        }
      }
    }
    return list;
  }

  List<String> _parseCsvRow(String line) {
    final List<String> result = [];
    final StringBuffer current = StringBuffer();
    bool insideQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final char = line[i];
      if (char == '"') {
        if (insideQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          insideQuotes = !insideQuotes;
        }
      } else if (char == ',' && !insideQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(char);
      }
    }
    result.add(current.toString());
    return result;
  }

  /// Records deduction using ONLY batchId, productName, and quantityDeducted
  /// (plus optional operatorNotes). Date and Remaining Balance are auto-managed by Google Sheets.
  Future<Map<String, dynamic>> recordDeduction({
    required String batchId,
    required String productName,
    required int quantityDeducted,
    String operatorNotes = '',
    String idempotencyKey = '',
  }) async {
    await init();
    final cleanBatch = batchId.trim().toUpperCase();
    final cleanNotes = operatorNotes.trim();

    if (cleanBatch.isEmpty) {
      return {
        'success': false,
        'synced': false,
        'message': 'Batch ID is required.',
      };
    }
    if (quantityDeducted <= 0) {
      return {
        'success': false,
        'synced': false,
        'message': 'Quantity must be greater than zero.',
      };
    }

    final matched = CatalogMatcher.findBestMatch(cachedProducts, productName);
    if (matched == null) {
      return {
        'success': false,
        'synced': false,
        'message': 'Cannot record deduction: "$productName" is not in the registered catalog.',
      };
    }

    final officialProductName = matched.productName;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final resolvedIdemp = idempotencyKey.trim().isNotEmpty
        ? idempotencyKey.trim()
        : 'idemp_${cleanBatch}_${quantityDeducted}_$nowMs';

    // Deduplication Lock: prevent identical rapid duplicate deductions within 20s
    final isDuplicate = _localEntries.any((e) {
      if (resolvedIdemp.isNotEmpty && e.idempotencyKey == resolvedIdemp) {
        return true;
      }
      if (e.batchId.toUpperCase() == cleanBatch &&
          e.productName.toLowerCase() == officialProductName.toLowerCase() &&
          e.quantityDeducted == quantityDeducted) {
        final idTime = int.tryParse(e.id.replaceFirst('ded_', '')) ?? 0;
        return (nowMs - idTime) < 20000;
      }
      return false;
    });

    if (isDuplicate) {
      return {
        'success': false,
        'synced': false,
        'isDuplicate': true,
        'message':
            'Duplicate blocked: -$quantityDeducted units of $officialProductName ($cleanBatch) was already recorded moments ago.',
      };
    }

    final newEntry = DeductionEntry(
      id: 'ded_$nowMs',
      date: '',
      batchId: cleanBatch,
      productName: officialProductName,
      quantityDeducted: quantityDeducted,
      remainingBalance: '',
      operatorNotes: cleanNotes,
      idempotencyKey: resolvedIdemp,
      isSynced: false,
    );

    if (hasScriptUrl) {
      final payload = _buildDeductionPayload(newEntry);
      final sent = await _sendToAppsScript(payload);
      if (sent) {
        _fetchGeneration++;
        newEntry.isSynced = true;
        _localEntries.insert(0, newEntry);
        await _saveLocalEntries();
        await _adjustLocalProductStock(officialProductName, -quantityDeducted);
        connectionNotifier.value = const SheetConnectionState(
          status: SheetConnectionStatus.connected,
          message: 'Connected to Google Sheet',
        );

        return {
          'success': true,
          'synced': true,
          'message': 'Deduction successfully recorded to Google Sheets!',
          'entry': newEntry,
        };
      }
    }

    _fetchGeneration++;
    newEntry.isSynced = false;
    _localEntries.insert(0, newEntry);
    await _saveLocalEntries();
    await _adjustLocalProductStock(officialProductName, -quantityDeducted);

    connectionNotifier.value = SheetConnectionState(
      status: hasScriptUrl
          ? SheetConnectionStatus.disconnected
          : SheetConnectionStatus.notConfigured,
      message: hasScriptUrl
          ? (_lastNetworkError ?? 'Could not reach Google Sheet')
          : 'Google Sheet is not connected. Configure your Apps Script URL.',
    );

    return {
      'success': true,
      'synced': false,
      'message': hasScriptUrl
          ? 'Sheet not reachable — saved to offline queue.'
          : 'Sheet not connected — saved to offline queue.',
      'entry': newEntry,
    };
  }

  Map<String, dynamic> _buildDeductionPayload(DeductionEntry entry) => {
        'batchId': entry.batchId,
        'productName': entry.productName,
        'quantityDeducted': entry.quantityDeducted,
        if (entry.operatorNotes.isNotEmpty) 'operatorNotes': entry.operatorNotes,
        if (entry.idempotencyKey.isNotEmpty) 'idempotencyKey': entry.idempotencyKey,
      };

  /// Deletes a local entry and restores local inventory balance.
  Future<bool> deleteEntry(String entryId) async {
    await init();
    final index = _localEntries.indexWhere((e) => e.id == entryId);
    if (index == -1) return false;
    final entry = _localEntries.removeAt(index);
    await _saveLocalEntries();
    await _adjustLocalProductStock(entry.productName, entry.quantityDeducted);
    return true;
  }

  /// Purges local entries whose product name is not in the registered catalog or
  /// that share an identical idempotency key.
  Future<int> cleanInvalidAndDuplicateEntries() async {
    await init();
    final List<DeductionEntry> kept = [];
    final Set<String> seenKeys = {};
    int removedCount = 0;

    for (final entry in _localEntries) {
      final matched = CatalogMatcher.findBestMatch(cachedProducts, entry.productName);
      if (matched == null) {
        removedCount++;
        continue;
      }

      if (entry.idempotencyKey.isNotEmpty) {
        if (seenKeys.contains(entry.idempotencyKey)) {
          removedCount++;
          continue;
        }
        seenKeys.add(entry.idempotencyKey);
      }
      kept.add(entry);
    }

    if (removedCount > 0) {
      _localEntries = kept;
      await _saveLocalEntries();
    }
    return removedCount;
  }

  String? _checkAuthGate(http.Response response) {
    if (response.body.contains('accounts.google.com') ||
        response.body.contains('ServiceLogin') ||
        response.statusCode == 401 ||
        response.statusCode == 403) {
      return 'Google Login required! In Apps Script, set "Who has access" to "Anyone".';
    }
    return null;
  }

  Map<String, dynamic>? _decodeScriptJson(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _sendToAppsScript(Map<String, dynamic> payload) async {
    if (!hasScriptUrl) {
      _lastNetworkError = 'No Web App URL configured';
      return false;
    }
    _lastNetworkError = null;

    // Method 1: HTTP POST with text/plain (avoids CORS preflight in browsers)
    try {
      final response = await _httpClient
          .post(
            Uri.parse(_appsScriptUrl),
            headers: {'Content-Type': 'text/plain;charset=utf-8'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 12));

      final authErr = _checkAuthGate(response);
      if (authErr != null) {
        _lastNetworkError = authErr;
        return false;
      }

      if (response.statusCode >= 200 && response.statusCode < 400) {
        final data = _decodeScriptJson(response.body);
        if (data == null) {
          _lastNetworkError = 'Unexpected non-JSON response from Web App';
        } else if (data['status'] == 'error') {
          _lastNetworkError = data['message']?.toString() ?? 'Script error';
        } else {
          return true;
        }
      } else {
        _lastNetworkError = 'Server returned HTTP ${response.statusCode}';
      }
    } catch (e) {
      _lastNetworkError = 'POST error: $e';
      debugPrint('Apps Script POST failed, trying GET fallback: $e');
    }

    // Method 2: HTTP GET with query parameters (idempotencyKey prevents double-logging)
    try {
      final queryParams = <String, String>{
        'action': 'record',
        'batchId': payload['batchId']?.toString() ?? '',
        'productName': payload['productName']?.toString() ?? '',
        'quantityDeducted': payload['quantityDeducted']?.toString() ?? '',
        if ((payload['operatorNotes']?.toString() ?? '').isNotEmpty)
          'operatorNotes': payload['operatorNotes'].toString(),
        if ((payload['idempotencyKey']?.toString() ?? '').isNotEmpty)
          'idempotencyKey': payload['idempotencyKey'].toString(),
      };
      final uri = Uri.parse(_appsScriptUrl).replace(queryParameters: queryParams);
      final response = await _httpClient.get(uri).timeout(const Duration(seconds: 12));

      final authErr = _checkAuthGate(response);
      if (authErr != null) {
        _lastNetworkError = authErr;
        return false;
      }

      if (response.statusCode >= 200 && response.statusCode < 400) {
        final data = _decodeScriptJson(response.body);
        if (data == null) {
          _lastNetworkError = 'Unexpected non-JSON response from Web App';
          return false;
        }
        if (data['status'] == 'error') {
          _lastNetworkError = data['message']?.toString() ?? 'Script error';
          return false;
        }
        _lastNetworkError = null;
        return true;
      }
      _lastNetworkError = 'Server returned HTTP ${response.statusCode}';
    } catch (e) {
      _lastNetworkError = 'GET error: $e';
      debugPrint('Apps Script GET fallback failed: $e');
    }

    return false;
  }

  Future<void> _adjustLocalProductStock(String productName, int delta) async {
    final index = _cachedProducts.indexWhere(
      (p) => p.productName.toLowerCase() == productName.toLowerCase(),
    );
    if (index == -1) return;

    final old = _cachedProducts[index];
    final newCurrent = (old.currentStock + delta).clamp(0, 999999);
    final newDeducted = (old.totalDeducted - delta).clamp(0, 999999);
    _cachedProducts[index] = ProductItem.fromStock(
      productName: old.productName,
      startingStock: old.startingStock,
      totalDeducted: newDeducted,
      currentStock: newCurrent,
    );
    await _saveProductsCache();
  }

  /// Retries syncing any un-synced entries and returns detailed result.
  Future<SyncResult> syncPendingEntries() async {
    await init();
    final pending = _localEntries.where((e) => !e.isSynced).toList();
    if (!hasScriptUrl) {
      return SyncResult(
        syncedCount: 0,
        totalCount: pending.length,
        errorMessage: 'No Web App URL configured',
      );
    }
    if (pending.isEmpty) {
      return SyncResult(syncedCount: 0, totalCount: 0);
    }

    int syncedCount = 0;
    for (final entry in pending) {
      final sent = await _sendToAppsScript(_buildDeductionPayload(entry));
      if (sent) {
        entry.isSynced = true;
        syncedCount++;
      }
    }

    if (syncedCount > 0) {
      await _saveLocalEntries();
    }

    if (syncedCount == pending.length) {
      connectionNotifier.value = const SheetConnectionState(
        status: SheetConnectionStatus.connected,
        message: 'Connected to Google Sheet',
      );
    } else if (_lastNetworkError != null) {
      connectionNotifier.value = SheetConnectionState(
        status: SheetConnectionStatus.disconnected,
        message: _lastNetworkError!,
      );
    }

    return SyncResult(
      syncedCount: syncedCount,
      totalCount: pending.length,
      errorMessage: syncedCount == pending.length ? null : _lastNetworkError,
    );
  }
}

enum SheetConnectionStatus {
  checking,
  connected,
  notConfigured,
  disconnected,
}

class SheetConnectionState {
  final SheetConnectionStatus status;
  final String message;

  const SheetConnectionState({
    required this.status,
    required this.message,
  });

  bool get isWarning =>
      status == SheetConnectionStatus.notConfigured ||
      status == SheetConnectionStatus.disconnected;
}

class SyncResult {
  final int syncedCount;
  final int totalCount;
  final String? errorMessage;

  SyncResult({
    required this.syncedCount,
    required this.totalCount,
    this.errorMessage,
  });
}
