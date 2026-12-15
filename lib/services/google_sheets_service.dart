import 'dart:convert';
import 'dart:io' show Directory, File;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/deduction_entry.dart';
import '../models/product_model.dart';

class GoogleSheetsService {
  static const String spreadsheetId = '1PsnSG2QzWWaBf8V7nYXviUGqhH4crNPCNlk15m5hfFU';
  static const String sheetUrl = 'https://docs.google.com/spreadsheets/d/$spreadsheetId/edit?gid=0#gid=0';
  
  static const String masterCsvUrl = 'https://docs.google.com/spreadsheets/d/$spreadsheetId/export?format=csv&gid=0';
  static const String deductionCsvUrl = 'https://docs.google.com/spreadsheets/d/$spreadsheetId/export?format=csv&gid=975697915';

  static const String _prefKeyScriptUrl = 'apps_script_url';
  static const String _prefKeyLocalEntries = 'local_deduction_entries';
  static const String _prefKeyThemeMode = 'app_theme_mode';
  static const String _prefKeyProducts = 'cached_products_list';

  // Singleton instance
  static final GoogleSheetsService _instance = GoogleSheetsService._internal();
  factory GoogleSheetsService() => _instance;
  GoogleSheetsService._internal();

  final http.Client _httpClient = http.Client();
  String _appsScriptUrl = '';
  String _themeMode = 'system';
  List<ProductItem> _cachedProducts = [];
  List<DeductionEntry> _localEntries = [];
  DateTime? _lastProductsSyncAt;
  DateTime? _lastProductsAttemptAt;
  int _fetchGeneration = 0;
  Future<List<ProductItem>>? _inflightProductsFetch;
  Future<void> _fileWriteQueue = Future.value();
  static const Duration _productsTtl = Duration(seconds: 60);
  static const Duration _retryCooldown = Duration(seconds: 20);

  final ValueNotifier<SheetConnectionState> connectionNotifier =
      ValueNotifier<SheetConnectionState>(
    const SheetConnectionState(
      status: SheetConnectionStatus.checking,
      message: 'Checking Google Sheet connection...',
    ),
  );

  String get appsScriptUrl => _appsScriptUrl;
  String get themeMode => _themeMode;
  bool get hasScriptUrl => _appsScriptUrl.trim().isNotEmpty;
  bool get isSheetConnected =>
      connectionNotifier.value.status == SheetConnectionStatus.connected;
  List<ProductItem> get cachedProducts => _cachedProducts.isNotEmpty ? _cachedProducts : ProductItem.defaultProducts;
  List<DeductionEntry> get cachedEntries => List.unmodifiable(_localEntries);
  int get pendingSyncCount => _localEntries.where((e) => !e.isSynced).length;

  SharedPreferences? _prefsInstance;
  Future<SharedPreferences> get _prefs async => _prefsInstance ??= await SharedPreferences.getInstance();

  File? get _localFile {
    if (kIsWeb) return null;
    try {
      final dir = Directory('/data/data/com.parvypharma.rda.rda_app/files');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      return File('${dir.path}/app_cache.json');
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _readFileCache() {
    try {
      final file = _localFile;
      if (file != null && file.existsSync()) {
        final content = file.readAsStringSync();
        if (content.isNotEmpty) {
          return jsonDecode(content) as Map<String, dynamic>;
        }
      }
    } catch (e) {
      debugPrint('File cache read error: $e');
    }
    return {};
  }

  void _writeFileCache(String key, dynamic value) {
    _fileWriteQueue = _fileWriteQueue.then((_) async {
      try {
        final file = _localFile;
        if (file != null) {
          final map = _readFileCache();
          map[key] = value;
          await file.writeAsString(jsonEncode(map));
        }
      } catch (e) {
        debugPrint('File cache write error: $e');
      }
    });
  }

  void _saveProductsCache() {
    if (_cachedProducts.isNotEmpty) {
      final jsonList = _cachedProducts.map((p) => p.toJson()).toList();
      _writeFileCache(_prefKeyProducts, jsonList);
    }
  }

  Future<void> saveThemeMode(String mode) async {
    _themeMode = mode;
    _writeFileCache(_prefKeyThemeMode, mode);
    try {
      final p = await _prefs;
      await p.setString(_prefKeyThemeMode, mode);
    } catch (_) {}
  }

  Future<void> init() async {
    // 1. Read from instant file cache (synchronous, 0ms latency)
    final fileCache = _readFileCache();
    if (fileCache.containsKey(_prefKeyScriptUrl)) {
      _appsScriptUrl = fileCache[_prefKeyScriptUrl] as String? ?? '';
    }
    if (fileCache.containsKey(_prefKeyThemeMode)) {
      _themeMode = fileCache[_prefKeyThemeMode] as String? ?? 'system';
    }
    if (fileCache.containsKey(_prefKeyLocalEntries)) {
      try {
        final List<dynamic> list = fileCache[_prefKeyLocalEntries] as List<dynamic>? ?? [];
        _localEntries = list.map((e) => DeductionEntry.fromJson(e)).toList();
      } catch (_) {}
    }
    if (fileCache.containsKey(_prefKeyProducts)) {
      try {
        final List<dynamic> pList = fileCache[_prefKeyProducts] as List<dynamic>? ?? [];
        if (pList.isNotEmpty) {
          _cachedProducts = pList.map((e) => ProductItem.fromJson(e)).toList();
        }
      } catch (_) {}
    }

    // Fallback to pre-bundled 101 products immediately if cache is empty
    if (_cachedProducts.isEmpty) {
      _cachedProducts = ProductItem.defaultProducts;
      _saveProductsCache();
    }

    // 2. Also sync from SharedPreferences
    try {
      final p = await _prefs;
      final prefUrl = p.getString(_prefKeyScriptUrl);
      if (prefUrl != null && prefUrl.isNotEmpty) {
        _appsScriptUrl = prefUrl;
      }
      final prefTheme = p.getString(_prefKeyThemeMode);
      if (prefTheme != null && prefTheme.isNotEmpty) {
        _themeMode = prefTheme;
      }
      await _loadLocalEntries();
    } catch (e) {
      debugPrint('Preferences init notice: $e');
    }

    // Refresh connection status & catalog concurrently without blocking startup
    checkSheetConnection().catchError((_) => connectionNotifier.value);
    fetchProducts(forceRefresh: true).catchError((e) {
      debugPrint('Background fetchProducts error: $e');
      return cachedProducts;
    });
  }

  /// Checks whether the Google Sheet Apps Script endpoint is configured and reachable.
  Future<SheetConnectionState> checkSheetConnection() async {
    if (!hasScriptUrl) {
      final state = const SheetConnectionState(
        status: SheetConnectionStatus.notConfigured,
        message: 'Google Sheet is not connected. Add your Apps Script URL in Settings.',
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
          (isOk
              ? 'Connected to Google Sheet'
              : 'Unable to reach Google Sheet'),
    );
    connectionNotifier.value = state;
    return state;
  }

  Future<void> _loadLocalEntries() async {
    try {
      final p = await _prefs;
      final jsonStr = p.getString(_prefKeyLocalEntries);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final List<dynamic> list = jsonDecode(jsonStr);
        _localEntries = list.map((e) => DeductionEntry.fromJson(e)).toList();
      }
    } catch (e) {
      debugPrint('Error loading local entries: $e');
    }
  }

  Future<void> _saveLocalEntries() async {
    final jsonList = _localEntries.map((e) => e.toJson()).toList();
    _writeFileCache(_prefKeyLocalEntries, jsonList);
    try {
      final p = await _prefs;
      await p.setString(_prefKeyLocalEntries, jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving local entries to prefs: $e');
    }
  }

  Future<void> saveAppsScriptUrl(String url) async {
    _appsScriptUrl = url.trim();
    _fetchGeneration++;
    _lastProductsSyncAt = null;
    _lastProductsAttemptAt = null;
    _writeFileCache(_prefKeyScriptUrl, _appsScriptUrl);
    try {
      final p = await _prefs;
      await p.setString(_prefKeyScriptUrl, _appsScriptUrl);
    } catch (e) {
      debugPrint('Error saving script URL to prefs: $e');
    }
    if (!hasScriptUrl) {
      connectionNotifier.value = const SheetConnectionState(
        status: SheetConnectionStatus.notConfigured,
        message: 'Google Sheet is not connected. Add your Apps Script URL in Settings.',
      );
    }
  }

  /// Explicitly tests the Google Apps Script Web App URL
  Future<Map<String, dynamic>> testAppsScriptConnection(String url) async {
    url = url.trim();
    if (url.isEmpty) {
      return {'success': false, 'message': 'Please enter a URL'};
    }
    if (!url.startsWith('https://script.google.com/macros/s/')) {
      return {
        'success': false,
        'message': 'URL must start with https://script.google.com/macros/s/...'
      };
    }
    if (!url.endsWith('/exec')) {
      return {
        'success': false,
        'message': 'URL must end with /exec (do not use /edit or /dev)'
      };
    }

    try {
      final uri = Uri.parse(url).replace(queryParameters: {'action': 'test'});
      final response = await _httpClient.get(uri).timeout(const Duration(seconds: 10));

      if (response.body.contains('accounts.google.com') ||
          response.body.contains('ServiceLogin') ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        return {
          'success': false,
          'message': 'Google Login required! In Apps Script, set "Who has access" to "Anyone".'
        };
      }

      if (response.statusCode >= 200 && response.statusCode < 400) {
        try {
          final data = jsonDecode(response.body);
          if (data['status'] == 'success') {
            final msg = data['message']?.toString() ?? 'Connected successfully to Google Sheets!';
            connectionNotifier.value = SheetConnectionState(
              status: SheetConnectionStatus.connected,
              message: msg,
            );
            return {'success': true, 'message': msg};
          } else {
            final msg = 'Script error: ${data['message'] ?? response.body}';
            connectionNotifier.value = SheetConnectionState(
              status: SheetConnectionStatus.disconnected,
              message: msg,
            );
            return {'success': false, 'message': msg};
          }
        } catch (_) {
          final msg = 'Connected to Web App endpoint (HTTP ${response.statusCode})';
          connectionNotifier.value = SheetConnectionState(
            status: SheetConnectionStatus.connected,
            message: msg,
          );
          return {'success': true, 'message': msg};
        }
      } else {
        final msg = 'Server returned HTTP ${response.statusCode}';
        connectionNotifier.value = SheetConnectionState(
          status: SheetConnectionStatus.disconnected,
          message: msg,
        );
        return {'success': false, 'message': msg};
      }
    } catch (e) {
      final msg = 'Network error: $e';
      connectionNotifier.value = SheetConnectionState(
        status: SheetConnectionStatus.disconnected,
        message: msg,
      );
      return {'success': false, 'message': msg};
    }
  }

  /// Fetches products from Google Sheet CSV or Apps Script API
  /// Uses Stale-While-Revalidate: returns instantly if products are cached,
  /// then refreshes in background without blocking UI.
  Future<List<ProductItem>> fetchProducts({bool forceRefresh = false}) async {
    final now = DateTime.now();
    final isFresh = _lastProductsSyncAt != null &&
        now.difference(_lastProductsSyncAt!) < _productsTtl;
    final inCooldown = _lastProductsAttemptAt != null &&
        now.difference(_lastProductsAttemptAt!) < _retryCooldown;

    // Return immediately if cached; only trigger background refresh when TTL & retry cooldown allow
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
      // 1. Try Apps Script if configured
      if (hasScriptUrl) {
        try {
          final uri = Uri.parse(_appsScriptUrl).replace(queryParameters: {'action': 'products'});
          final response = await _httpClient.get(uri).timeout(const Duration(seconds: 10));
          if (response.statusCode == 200) {
            final data = jsonDecode(response.body);
            if (data['status'] == 'success' && data['products'] is List) {
              final list = (data['products'] as List).map((e) => ProductItem.fromJson(e)).toList();
              if (list.isNotEmpty) {
                if (generation == _fetchGeneration) {
                  _cachedProducts = list;
                  _lastProductsSyncAt = DateTime.now();
                  _saveProductsCache();
                }
                return _cachedProducts;
              }
            }
          }
        } catch (e) {
          debugPrint('Apps Script fetchProducts error: $e');
        }
      }

      // 2. Try Public CSV export (10s timeout)
      final csvUri = Uri.parse(masterCsvUrl);
      final response = await _httpClient.get(csvUri).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final lines = const LineSplitter().convert(response.body);
        final parsed = _parseMasterTrackerCsv(lines);
        if (parsed.isNotEmpty) {
          if (generation == _fetchGeneration) {
            _cachedProducts = parsed;
            _lastProductsSyncAt = DateTime.now();
            _saveProductsCache();
          }
          return _cachedProducts;
        }
      }
    } catch (e) {
      debugPrint('Error fetching products from Google Sheet: $e');
    }

    // 3. Fallback to pre-loaded full product list
    if (_cachedProducts.isEmpty) {
      _cachedProducts = ProductItem.defaultProducts;
      _saveProductsCache();
    }
    return _cachedProducts;
  }

  void _revalidateProductsInBackground() {
    if (_inflightProductsFetch != null) return;
    Future.microtask(() async {
      try {
        final gen = _fetchGeneration;
        final future = _fetchProductsInternal(gen);
        _inflightProductsFetch = future;
        await future;
      } catch (_) {
      } finally {
        _inflightProductsFetch = null;
      }
    });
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
        // First column might be leading comma from sheet formatting
        int offset = 0;
        if (cols[0].trim().isEmpty && cols.length > 5) {
          offset = 1;
        }

        final name = cols[offset].trim();
        if (name.isNotEmpty && !name.toLowerCase().contains('product name')) {
          final startStock = int.tryParse(cols[offset + 1].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
          final deducted = int.tryParse(cols[offset + 2].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
          final current = int.tryParse(cols[offset + 3].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
          final status = cols.length > offset + 4 ? cols[offset + 4].trim() : 'Adequate Stock';
          final alert = cols.length > offset + 5 ? cols[offset + 5].trim() : 'In Stock';

          products.add(ProductItem(
            productName: name,
            startingStock: startStock,
            totalDeducted: deducted,
            currentStock: current,
            stockStatus: status,
            shortageAlert: alert,
          ));
        }
      }
    }

    return products;
  }

  /// Fetches deduction logs from Google Sheet CSV or Apps Script
  Future<List<DeductionEntry>> fetchRecentDeductions() async {
    final List<DeductionEntry> results = [];

    try {
      final csvUri = Uri.parse(deductionCsvUrl);
      final response = await _httpClient.get(csvUri).timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final lines = const LineSplitter().convert(response.body);
        final parsed = _parseDeductionLogCsv(lines);

        // Keep unsynced local entries at top; authoritative synced rows (with Sheet-detected date & balance) come from CSV
        results.addAll(_localEntries.where((e) => !e.isSynced));
        results.addAll(parsed);
        results.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return results;
      }
    } catch (e) {
      debugPrint('Error fetching deduction log CSV: $e');
    }

    // Offline fallback: return local entries
    results.addAll(_localEntries);
    results.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return results;
  }

  List<DeductionEntry> _parseDeductionLogCsv(List<String> lines) {
    final List<DeductionEntry> list = [];
    if (lines.length <= 1) return list;

    // Header: Date,Batch ID,Product Name,Quantity Deducted,Remaining Balance,Operator / Notes
    for (int i = 1; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      final cols = _parseCsvRow(line);
      if (cols.length >= 4) {
        final date = cols[0].trim();
        final batchId = cols[1].trim();
        final prodName = cols[2].trim();
        final qty = int.tryParse(cols[3].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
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
        insideQuotes = !insideQuotes;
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

  /// Records deduction: pushes batchId, productName, and quantityDeducted only
  /// to Google Apps Script Web App if configured, otherwise queues safely locally.
  /// Date and remaining balance are auto-detected/calculated by Google Sheets.
  Future<Map<String, dynamic>> recordDeduction({
    required String batchId,
    required String productName,
    required int quantityDeducted,
    String operatorNotes = '',
  }) async {
    final cleanName = productName.trim();
    final cleanBatch = batchId.trim().toUpperCase();
    final cleanNotes = operatorNotes.trim();

    // 0. Strict Catalog Validation: Must match official 101 registered products
    ProductItem? matchedItem;
    final cleanQ = cleanName.toLowerCase();
    final normQ = cleanQ.replaceAll(RegExp(r'[\s\-_/]'), '');
    for (final p in cachedProducts) {
      if (p.productName.toLowerCase() == cleanQ) {
        matchedItem = p;
        break;
      }
    }
    if (matchedItem == null) {
      for (final p in cachedProducts) {
        final pNorm = p.productName.toLowerCase().replaceAll(RegExp(r'[\s\-_/]'), '');
        if (pNorm == normQ || '${normQ}ml' == pNorm || '${normQ}l' == pNorm || '${normQ}mg' == pNorm) {
          matchedItem = p;
          break;
        }
      }
    }
    if (matchedItem == null) {
      final volM = RegExp(r'\b(\d{2,5})\b').firstMatch(cleanQ);
      final famM = RegExp(r'\b([a-zA-Z]{2,6})\b').firstMatch(cleanQ);
      if (volM != null && famM != null) {
        final vol = volM.group(1)!;
        final fam = famM.group(1)!.toLowerCase();
        for (final p in cachedProducts) {
          final pLow = p.productName.toLowerCase();
          final pFam = RegExp(r'\b([a-zA-Z]{2,6})\b').firstMatch(pLow);
          final pVol = RegExp(r'\b(\d{2,5})\b').firstMatch(pLow);
          if (pFam != null && pFam.group(1)!.toLowerCase() == fam &&
              pVol != null && pVol.group(1) == vol) {
            matchedItem = p;
            break;
          }
        }
      }
    }
    if (matchedItem == null) {
      for (final p in cachedProducts) {
        if (cleanName.toLowerCase().contains(p.productName.toLowerCase())) {
          matchedItem = p;
          break;
        }
      }
    }

    final matched = matchedItem ?? ProductItem(productName: '', startingStock: 0, currentStock: 0);

    if (matched.productName.isEmpty) {
      return {
        'success': false,
        'synced': false,
        'message': 'Cannot record deduction: "$productName" is not in our registered 101 product catalog.',
      };
    }

    final officialProductName = matched.productName;

    // 0.1 Deduplication Lock: Prevent identical rapid duplicate deductions (within 20s)
    final nowTime = DateTime.now().millisecondsSinceEpoch;
    final isDuplicate = _localEntries.any((e) {
      if (e.batchId.toUpperCase() == cleanBatch &&
          e.productName.toLowerCase() == officialProductName.toLowerCase() &&
          e.quantityDeducted == quantityDeducted) {
        final idTime = int.tryParse(e.id.replaceFirst('ded_', '')) ?? 0;
        return (nowTime - idTime) < 20000;
      }
      return false;
    });

    if (isDuplicate) {
      return {
        'success': false,
        'synced': false,
        'isDuplicate': true,
        'message': 'Duplicate blocked: -$quantityDeducted units of $officialProductName ($cleanBatch) was already recorded moments ago.',
      };
    }

    final entryId = 'ded_${DateTime.now().millisecondsSinceEpoch}';
    final newEntry = DeductionEntry(
      id: entryId,
      date: '',
      batchId: cleanBatch,
      productName: officialProductName,
      quantityDeducted: quantityDeducted,
      remainingBalance: '',
      operatorNotes: cleanNotes,
      isSynced: false,
    );

    // 2. Try sending to Apps Script if configured (batchId, productName, quantityDeducted only)
    if (hasScriptUrl) {
      final payload = {
        'batchId': cleanBatch,
        'productName': officialProductName,
        'quantityDeducted': quantityDeducted,
        if (cleanNotes.isNotEmpty) 'operatorNotes': cleanNotes,
      };

      final sent = await _sendToAppsScript(payload);
      if (sent) {
        _fetchGeneration++;
        newEntry.isSynced = true;
        _localEntries.insert(0, newEntry);
        await _saveLocalEntries();
        _updateLocalProductStock(officialProductName, quantityDeducted);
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

    // 3. Fallback: Save in local storage
    _fetchGeneration++;
    newEntry.isSynced = false;
    _localEntries.insert(0, newEntry);
    await _saveLocalEntries();
    _updateLocalProductStock(officialProductName, quantityDeducted);

    connectionNotifier.value = SheetConnectionState(
      status: hasScriptUrl
          ? SheetConnectionStatus.disconnected
          : SheetConnectionStatus.notConfigured,
      message: hasScriptUrl
          ? (_lastNetworkError ?? 'Could not reach Google Sheet')
          : 'Google Sheet is not connected. Add your Apps Script URL in Settings.',
    );

    return {
      'success': true,
      'synced': false,
      'message': hasScriptUrl
          ? 'Sheet not reachable — saved to offline queue. Tap "Sync Now" in Settings to retry.'
          : 'Sheet not connected — saved locally! Configure Apps Script URL in Settings to sync.',
      'entry': newEntry,
    };
  }

  /// Deletes a local entry and restores local inventory balance
  Future<bool> deleteEntry(String entryId) async {
    final index = _localEntries.indexWhere((e) => e.id == entryId);
    if (index == -1) return false;
    final entry = _localEntries.removeAt(index);
    await _saveLocalEntries();

    final pIndex = _cachedProducts.indexWhere(
      (p) => p.productName.toLowerCase() == entry.productName.toLowerCase(),
    );
    if (pIndex != -1) {
      final p = _cachedProducts[pIndex];
      final newCurrent = p.currentStock + entry.quantityDeducted;
      final newDeducted = (p.totalDeducted - entry.quantityDeducted).clamp(0, 999999);
      _cachedProducts[pIndex] = ProductItem(
        productName: p.productName,
        startingStock: p.startingStock,
        totalDeducted: newDeducted,
        currentStock: newCurrent,
        stockStatus: newCurrent <= 500 ? 'Critical Shortage' : (newCurrent <= 2000 ? 'Monitor Stock' : 'Adequate Stock'),
        shortageAlert: newCurrent <= 500 ? 'Action: Urgent Reorder' : (newCurrent <= 2000 ? 'Prepare Order' : 'In Stock'),
      );
      _saveProductsCache();
    }
    return true;
  }

  /// Purges entries with invalid uncataloged product names and rapid duplicate entries
  Future<int> cleanInvalidAndDuplicateEntries() async {
    final validProductNames = cachedProducts.map((p) => p.productName.toLowerCase()).toSet();
    final List<DeductionEntry> kept = [];
    final Set<String> seenKeys = {};
    int removedCount = 0;

    for (final entry in _localEntries) {
      final isRecognized = validProductNames.contains(entry.productName.toLowerCase()) ||
          cachedProducts.any((p) =>
              p.productName.toLowerCase().replaceAll(RegExp(r'[\s\-_]'), '') ==
              entry.productName.toLowerCase().replaceAll(RegExp(r'[\s\-_]'), ''));

      if (!isRecognized) {
        removedCount++;
        continue;
      }

      final key = '${entry.date}_${entry.batchId.toUpperCase()}_${entry.productName.toLowerCase()}_${entry.quantityDeducted}';
      if (seenKeys.contains(key)) {
        removedCount++;
        continue;
      }
      seenKeys.add(key);
      kept.add(entry);
    }

    if (removedCount > 0) {
      _localEntries = kept;
      await _saveLocalEntries();
    }
    return removedCount;
  }

  String? _lastNetworkError;
  String? get lastNetworkError => _lastNetworkError;

  /// Sends deduction data to Google Apps Script using text/plain POST (CORS-safe)
  /// and automatically falls back to GET with query parameters if needed.
  Future<bool> _sendToAppsScript(Map<String, dynamic> payload) async {
    if (!hasScriptUrl) {
      _lastNetworkError = 'No Web App URL configured';
      return false;
    }

    _lastNetworkError = null;

    // Method 1: HTTP POST with text/plain (avoids CORS preflight in browsers)
    try {
      final response = await _httpClient.post(
        Uri.parse(_appsScriptUrl),
        headers: {'Content-Type': 'text/plain;charset=utf-8'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 12));

      if (response.body.contains('accounts.google.com') || response.body.contains('ServiceLogin')) {
        _lastNetworkError = 'Google Login required! Set "Who has access" to "Anyone" in Apps Script.';
      } else if (response.statusCode >= 200 && response.statusCode < 400) {
        try {
          final data = jsonDecode(response.body);
          if (data['status'] == 'error') {
            _lastNetworkError = data['message'] ?? 'Script error';
          } else {
            return true;
          }
        } catch (_) {
          return true;
        }
      } else {
        _lastNetworkError = 'Server returned HTTP ${response.statusCode}';
      }
    } catch (e) {
      _lastNetworkError = 'POST error: $e';
      debugPrint('Apps Script POST failed, trying GET fallback: $e');
    }

    // Method 2: HTTP GET with query parameters (immune to browser CORS / preflight checks)
    try {
      final queryParams = {
        'action': 'record',
        'batchId': payload['batchId']?.toString() ?? '',
        'productName': payload['productName']?.toString() ?? '',
        'quantityDeducted': payload['quantityDeducted']?.toString() ?? '',
        if ((payload['operatorNotes']?.toString() ?? '').isNotEmpty)
          'operatorNotes': payload['operatorNotes'].toString(),
      };
      final uri = Uri.parse(_appsScriptUrl).replace(queryParameters: queryParams);
      final response = await _httpClient.get(uri).timeout(const Duration(seconds: 12));

      if (response.body.contains('accounts.google.com') || response.body.contains('ServiceLogin')) {
        _lastNetworkError = 'Google Login required! Set "Who has access" to "Anyone" in Apps Script.';
        return false;
      }

      if (response.statusCode >= 200 && response.statusCode < 400) {
        try {
          final data = jsonDecode(response.body);
          if (data['status'] == 'error') {
            _lastNetworkError = data['message'] ?? 'Script error';
            return false;
          }
        } catch (_) {}
        _lastNetworkError = null;
        return true;
      } else {
        _lastNetworkError = 'Server returned HTTP ${response.statusCode}';
      }
    } catch (e) {
      _lastNetworkError = 'GET error: $e';
      debugPrint('Apps Script GET fallback failed: $e');
    }

    return false;
  }

  void _updateLocalProductStock(String productName, int quantityDeducted) {
    final index = _cachedProducts.indexWhere(
      (p) => p.productName.toLowerCase() == productName.toLowerCase(),
    );
    if (index != -1) {
      final old = _cachedProducts[index];
      final newCurrent = (old.currentStock - quantityDeducted).clamp(0, 999999);
      final newDeducted = old.totalDeducted + quantityDeducted;
      _cachedProducts[index] = ProductItem(
        productName: old.productName,
        startingStock: old.startingStock,
        totalDeducted: newDeducted,
        currentStock: newCurrent,
        stockStatus: newCurrent <= 500 ? 'Critical Shortage' : (newCurrent <= 2000 ? 'Monitor Stock' : 'Adequate Stock'),
        shortageAlert: newCurrent <= 500 ? 'Action: Urgent Reorder' : (newCurrent <= 2000 ? 'Prepare Order' : 'In Stock'),
      );
    }
  }

  /// Retries syncing any un-synced entries and returns detailed result
  Future<SyncResult> syncPendingEntries() async {
    final pending = _localEntries.where((e) => !e.isSynced).toList();
    if (!hasScriptUrl) {
      return SyncResult(syncedCount: 0, totalCount: pending.length, errorMessage: 'No Web App URL configured');
    }
    if (pending.isEmpty) {
      return SyncResult(syncedCount: 0, totalCount: 0);
    }

    int syncedCount = 0;

    for (final entry in pending) {
      final payload = {
        'batchId': entry.batchId,
        'productName': entry.productName,
        'quantityDeducted': entry.quantityDeducted,
        if (entry.operatorNotes.isNotEmpty) 'operatorNotes': entry.operatorNotes,
      };

      final sent = await _sendToAppsScript(payload);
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

  List<DeductionEntry> get pendingEntries => _localEntries.where((e) => !e.isSynced).toList();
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
