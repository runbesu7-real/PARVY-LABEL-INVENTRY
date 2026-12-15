/**
 * Google Apps Script for Parvy Pharma Label Inventory Tracker & Deduction App
 * Integrated with Sai AI Assistant
 * Target Spreadsheet ID: 1PsnSG2QzWWaBf8V7nYXviUGqhH4crNPCNlk15m5hfFU
 * 
 * STRICT SECURITY & PERMISSION POLICY:
 * 1. READ ACCESS ONLY to 'Label Inventory Tracker'.
 * 2. WRITE ACCESS ONLY to 'Batch Deduction Log' via recordDeduction().
 * 3. NO OTHER WRITES: All requests attempting to alter sheet structure, headers,
 *    formulas, permissions, or any other sheets are strictly rejected.
 * 4. Narrowly scoped server functions:
 *    - getInventory()
 *    - getBatchHistory(limit)
 *    - getInventoryAnalysis()
 *    - validateDeduction(productName, batchId, quantity)
 *    - recordDeduction(batchId, productName, quantityDeducted, operatorNotes, idempotencyKey)
 */

const TARGET_SPREADSHEET_ID = "1PsnSG2QzWWaBf8V7nYXviUGqhH4crNPCNlk15m5hfFU";
const DEDUCTION_SHEET_NAME = "Batch Deduction Log";
const TRACKER_SHEET_NAME = "Label Inventory Tracker";
const DEDUCTION_SHEET_GID = 975697915;
const TRACKER_SHEET_GID = 0;

function getActiveOrTargetSpreadsheet() {
  try {
    var ss = SpreadsheetApp.getActiveSpreadsheet();
    if (ss) return ss;
  } catch (e) {}
  return SpreadsheetApp.openById(TARGET_SPREADSHEET_ID);
}

function getDeductionSheet(ss) {
  ss = ss || getActiveOrTargetSpreadsheet();
  var sheet = ss.getSheetByName(DEDUCTION_SHEET_NAME);
  if (!sheet) {
    var sheets = ss.getSheets();
    for (var i = 0; i < sheets.length; i++) {
      if (sheets[i].getSheetId() === DEDUCTION_SHEET_GID) {
        return sheets[i];
      }
    }
    throw new Error("Target sheet '" + DEDUCTION_SHEET_NAME + "' (GID " + DEDUCTION_SHEET_GID + ") not found.");
  }
  return sheet;
}

function getTrackerSheet(ss) {
  ss = ss || getActiveOrTargetSpreadsheet();
  var sheet = ss.getSheetByName(TRACKER_SHEET_NAME);
  if (!sheet) {
    var sheets = ss.getSheets();
    for (var i = 0; i < sheets.length; i++) {
      if (sheets[i].getSheetId() === TRACKER_SHEET_GID) {
        return sheets[i];
      }
    }
    sheet = sheets[0];
  }
  return sheet;
}

/**
 * Finds the first empty row where Batch ID (Col B) and Product Name (Col C) are blank,
 * and writes ONLY Batch ID (Col B), Product Name (Col C), and Quantity Deducted (Col D),
 * plus Operator Notes (Col F) if provided. Never overwrites Col A (Date) or Col E (Remaining Balance).
 */
function appendDeductionFieldsOnly(sheet, batchId, productName, quantityDeducted, operatorNotes) {
  var data = sheet.getDataRange().getValues();
  var targetRow = -1;

  for (var i = 1; i < data.length; i++) {
    var batchVal = String(data[i][1] || '').trim();
    var prodVal = String(data[i][2] || '').trim();
    if (batchVal === '' && prodVal === '') {
      targetRow = i + 1;
      break;
    }
  }

  if (targetRow === -1) {
    targetRow = data.length + 1;
  }

  // Write ONLY Columns B (2), C (3), D (4) so Sheet auto-detects Date (Col A) and Remaining Balance (Col E)
  sheet.getRange(targetRow, 2, 1, 3).setValues([[batchId, productName, quantityDeducted]]);
  if (operatorNotes) {
    sheet.getRange(targetRow, 6).setValue(operatorNotes);
  }
  return targetRow;
}

/**
 * Narrowly Scoped Server Function 1: getInventory()
 * Read-only retrieval of tracked pharmaceutical SKUs and balances.
 */
function getInventory() {
  var trackerSheet = getTrackerSheet();
  var data = trackerSheet.getDataRange().getValues();
  var products = [];

  var headerRow = -1;
  var prodCol = -1;
  for (var r = 0; r < Math.min(10, data.length); r++) {
    for (var c = 0; c < data[r].length; c++) {
      if (String(data[r][c]).toLowerCase().indexOf("product name") !== -1) {
        headerRow = r;
        prodCol = c;
        break;
      }
    }
    if (headerRow !== -1) break;
  }

  if (headerRow === -1) {
    headerRow = 4;
    prodCol = 1;
  }

  for (var i = headerRow + 1; i < data.length; i++) {
    var name = String(data[i][prodCol] || '').trim();
    if (name) {
      var startingStock = parseInt(String(data[i][prodCol + 1] || '0').replace(/,/g, ''), 10) || 0;
      var totalDeducted = parseInt(String(data[i][prodCol + 2] || '0').replace(/,/g, ''), 10) || 0;
      var currentStock = parseInt(String(data[i][prodCol + 3] || '0').replace(/,/g, ''), 10) || 0;
      var stockStatus = String(data[i][prodCol + 4] || '').trim();
      var shortageAlert = String(data[i][prodCol + 5] || '').trim();

      products.push({
        productName: name,
        startingStock: startingStock,
        totalDeducted: totalDeducted,
        currentStock: currentStock,
        stockStatus: stockStatus,
        shortageAlert: shortageAlert
      });
    }
  }

  return products;
}

/**
 * Narrowly Scoped Server Function 2: getBatchHistory()
 * Read-only retrieval of recent deduction audit logs.
 */
function getBatchHistory(limit) {
  limit = limit || 100;
  var sheet = getDeductionSheet();
  var data = sheet.getDataRange().getValues();
  var deductions = [];

  for (var i = 1; i < data.length; i++) {
    var row = data[i];
    if (row[1] || row[2]) {
      var dateVal = row[0];
      if (dateVal instanceof Date) {
        dateVal = Utilities.formatDate(dateVal, "GMT+5:30", "dd-MM-yyyy");
      } else {
        dateVal = String(dateVal || '').trim();
      }

      deductions.push({
        row: i + 1,
        date: dateVal,
        batchId: String(row[1] || '').trim(),
        productName: String(row[2] || '').trim(),
        quantityDeducted: parseInt(String(row[3] || '0').replace(/,/g, ''), 10) || 0,
        remainingBalance: String(row[4] || '').trim(),
        operatorNotes: String(row[5] || '').trim()
      });
    }
  }

  return deductions.reverse().slice(0, limit);
}

/**
 * Narrowly Scoped Server Function 3: getInventoryAnalysis()
 * Read-only computation of aggregate catalog metrics and shortage risks.
 */
function getInventoryAnalysis() {
  var inventory = getInventory();
  var totalSkus = inventory.length;
  var totalStarting = 0;
  var totalDeducted = 0;
  var totalCurrent = 0;
  var critical = [];
  var low = [];
  var monitor = [];
  var adequate = [];

  for (var i = 0; i < inventory.length; i++) {
    var p = inventory[i];
    totalStarting += p.startingStock;
    totalDeducted += p.totalDeducted;
    totalCurrent += p.currentStock;

    var status = p.stockStatus.toLowerCase();
    if (status.indexOf("critical") !== -1) {
      critical.push(p);
    } else if (status.indexOf("low") !== -1) {
      low.push(p);
    } else if (status.indexOf("monitor") !== -1) {
      monitor.push(p);
    } else {
      adequate.push(p);
    }
  }

  return {
    totalSkus: totalSkus,
    totalStartingStock: totalStarting,
    totalUnitsDeducted: totalDeducted,
    totalCurrentStock: totalCurrent,
    criticalCount: critical.length,
    lowCount: low.length,
    monitorCount: monitor.length,
    adequateCount: adequate.length,
    criticalItems: critical.slice(0, 10),
    lowItems: low.slice(0, 10),
    topDeducted: inventory.sort(function(a, b) { return b.totalDeducted - a.totalDeducted; }).slice(0, 5)
  };
}

/**
 * Helper to fetch a product's current stock from the master tracker sheet.
 */
function getProductStock(trackerSheet, productName) {
  if (!trackerSheet) return -1;
  var data = trackerSheet.getDataRange().getValues();
  for (var r = 0; r < data.length; r++) {
    var row = data[r];
    for (var c = 0; c < row.length; c++) {
      if (String(row[c]).trim().toLowerCase() === productName.toLowerCase()) {
        var currentStockVal = row[c + 3];
        var parsed = parseInt(String(currentStockVal).replace(/,/g, ''), 10);
        return isNaN(parsed) ? 0 : parsed;
      }
    }
  }
  return -1;
}

/**
 * Narrowly Scoped Server Function 4: validateDeduction()
 * Server-side validation of proposed transaction without writing data.
 */
function validateDeduction(productName, batchId, quantity) {
  productName = String(productName || '').trim();
  batchId = String(batchId || '').trim();
  quantity = parseInt(String(quantity || '0').replace(/[^0-9]/g, ''), 10) || 0;

  if (!productName) {
    return { valid: false, message: "Product Name is required." };
  }
  if (!batchId) {
    return { valid: false, message: "Batch ID is required by pharmaceutical regulations." };
  }
  if (quantity <= 0) {
    return { valid: false, message: "Quantity deducted must be greater than zero." };
  }

  var ss = getActiveOrTargetSpreadsheet();
  var trackerSheet = getTrackerSheet(ss);
  var currentStock = getProductStock(trackerSheet, productName);

  if (currentStock === -1) {
    return { valid: false, message: "Product '" + productName + "' was not found in registered catalog." };
  }
  if (quantity > currentStock) {
    return {
      valid: false,
      message: "Insufficient stock. Requested " + quantity + " units, but only " + currentStock + " units available.",
      availableStock: currentStock
    };
  }

  return {
    valid: true,
    productName: productName,
    batchId: batchId,
    quantity: quantity,
    availableStock: currentStock,
    projectedRemaining: currentStock - quantity
  };
}

/**
 * Narrowly Scoped Server Function 5: recordDeduction()
 * Sole authorized write method. Strictly writes ONLY to "Batch Deduction Log".
 */
function recordDeduction(payload) {
  var lock = LockService.getScriptLock();
  var acquired = lock.tryLock(15000);
  if (!acquired) {
    return { status: 'error', message: 'Server busy. Another deduction transaction is currently processing.' };
  }

  try {
    var productName = String(payload.productName || '').trim();
    var batchId = String(payload.batchId || '').trim();
    var quantityDeducted = parseInt(String(payload.quantityDeducted || '0').replace(/[^0-9]/g, ''), 10) || 0;
    var operatorNotes = String(payload.operatorNotes || '').trim();
    var idempotencyKey = String(payload.idempotencyKey || '').trim();

    // 1. Strict Input Validation
    if (!productName) return { status: 'error', message: 'Product Name is mandatory.' };
    if (!batchId) return { status: 'error', message: 'Batch ID is mandatory for compliance.' };
    if (quantityDeducted <= 0) return { status: 'error', message: 'Quantity deducted must be positive.' };

    var ss = getActiveOrTargetSpreadsheet();
    var deductionSheet = getDeductionSheet(ss);

    // 2. Server-Side Idempotency & Duplicate Protection
    var recentLogs = deductionSheet.getDataRange().getValues();
    var checkRows = Math.min(25, recentLogs.length - 1);
    for (var i = recentLogs.length - 1; i >= recentLogs.length - checkRows && i >= 1; i--) {
      var rBatch = String(recentLogs[i][1] || '').trim();
      var rProd = String(recentLogs[i][2] || '').trim();
      var rQty = parseInt(String(recentLogs[i][3] || '0').replace(/,/g, ''), 10) || 0;
      var rNotes = String(recentLogs[i][5] || '').trim();

      // If matching identical entry within recent log
      if (rBatch.toUpperCase() === batchId.toUpperCase() &&
          rProd.toLowerCase() === productName.toLowerCase() && rQty === quantityDeducted) {
        if (idempotencyKey && rNotes.indexOf(idempotencyKey) !== -1) {
          return {
            status: 'success',
            isDuplicate: true,
            message: 'Transaction already recorded (idempotency match).',
            data: { row: i + 1, batchId: batchId, productName: productName, quantityDeducted: quantityDeducted }
          };
        }
      }
    }

    if (idempotencyKey && operatorNotes.indexOf(idempotencyKey) === -1) {
      operatorNotes = operatorNotes ? operatorNotes + " | Ref:" + idempotencyKey : "Ref:" + idempotencyKey;
    }

    // 3. Authorized Append to Batch Deduction Log ONLY (batchId, productName, quantityDeducted only;
    //    Date [Col A] and Remaining Balance [Col E] are auto-managed by Google Sheets)
    var insertedRow = appendDeductionFieldsOnly(
      deductionSheet,
      batchId,
      productName,
      quantityDeducted,
      operatorNotes
    );

    return {
      status: 'success',
      message: 'Deduction recorded successfully on row ' + insertedRow,
      data: {
        row: insertedRow,
        batchId: batchId,
        productName: productName,
        quantityDeducted: quantityDeducted,
        operatorNotes: operatorNotes
      }
    };

  } finally {
    lock.releaseLock();
  }
}

function doPost(e) {
  try {
    var data = {};
    if (e && e.postData && e.postData.contents) {
      try {
        data = JSON.parse(e.postData.contents);
      } catch (err) {
        data = e.parameter || {};
      }
    } else if (e && e.parameter) {
      data = e.parameter;
    }

    var action = (data.action || '').toLowerCase();

    // Security check: Reject any write action that is not authorized deduction
    if (action === 'validate' || action === 'validate_deduction') {
      return responseJson(validateDeduction(data.productName, data.batchId, data.quantityDeducted || data.quantity));
    }

    // Default POST is strictly recordDeduction
    return responseJson(recordDeduction(data));

  } catch (err) {
    return responseJson({ status: 'error', message: err.toString() });
  }
}

function doGet(e) {
  try {
    var action = (e && e.parameter && e.parameter.action ? e.parameter.action : '').toLowerCase();

    // Health check
    if (action === 'test') {
      var ss = getActiveOrTargetSpreadsheet();
      return responseJson({
        status: 'success',
        message: 'Connected to ' + ss.getName(),
        assistant: 'Sai',
        spreadsheetId: ss.getId()
      });
    }

    // Scoped Function 1: getInventory
    if (action === 'inventory' || action === 'products') {
      return responseJson({
        status: 'success',
        products: getInventory()
      });
    }

    // Scoped Function 2: getBatchHistory
    if (action === 'history' || action === 'batch_history') {
      var limit = parseInt(e.parameter.limit || '100', 10);
      return responseJson({
        status: 'success',
        deductions: getBatchHistory(limit)
      });
    }

    // Scoped Function 3: getInventoryAnalysis
    if (action === 'analysis' || action === 'inventory_analysis') {
      return responseJson({
        status: 'success',
        analysis: getInventoryAnalysis()
      });
    }

    // Scoped Function 4: validateDeduction
    if (action === 'validate' || action === 'validate_deduction') {
      return responseJson(validateDeduction(
        e.parameter.productName,
        e.parameter.batchId,
        e.parameter.quantityDeducted || e.parameter.quantity
      ));
    }

    // Safe GET-based record deduction for web clients
    if (action === 'record' || action === 'record_deduction') {
      return responseJson(recordDeduction(e.parameter));
    }

    // Default read returns both inventory and recent history
    var defaultSs = getActiveOrTargetSpreadsheet();
    return responseJson({
      status: 'success',
      assistant: 'Sai',
      spreadsheetTitle: defaultSs.getName(),
      products: getInventory(),
      deductions: getBatchHistory(20)
    });

  } catch (err) {
    return responseJson({ status: 'error', message: err.toString() });
  }
}

function responseJson(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj))
    .setMimeType(ContentService.MimeType.JSON);
}
