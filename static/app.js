(() => {
  "use strict";

  const state = {
    activeSlip: null,
    activeTab: "history",
    busy: false,
    editsByEntryId: {},
  };

  const el = {
    sheetsStatusPill: document.getElementById("sheetsStatusPill"),
    sheetsStatusText: document.getElementById("sheetsStatusText"),
    lastSyncText: document.getElementById("lastSyncText"),
    reconcileAllBtn: document.getElementById("reconcileAllBtn"),
    syncNowBtn: document.getElementById("syncNowBtn"),
    statusBanner: document.getElementById("statusBanner"),
    statusBannerMessage: document.getElementById("statusBannerMessage"),
    dismissBannerBtn: document.getElementById("dismissBannerBtn"),
    kpiExtracted: document.getElementById("kpiExtracted"),
    kpiTotalLabels: document.getElementById("kpiTotalLabels"),
    kpiProcessed: document.getElementById("kpiProcessed"),
    kpiFailed: document.getElementById("kpiFailed"),
    kpiPendingSync: document.getElementById("kpiPendingSync"),
    kpiStockSummary: document.getElementById("kpiStockSummary"),
    dropzone: document.getElementById("dropzone"),
    fileInput: document.getElementById("fileInput"),
    cameraInput: document.getElementById("cameraInput"),
    imagePreviewBox: document.getElementById("imagePreviewBox"),
    imagePreviewImg: document.getElementById("imagePreviewImg"),
    imageFileName: document.getElementById("imageFileName"),
    ocrProgressText: document.getElementById("ocrProgressText"),
    recentSlipsContainer: document.getElementById("recentSlipsContainer"),
    activeSlipMeta: document.getElementById("activeSlipMeta"),
    slipActionButtons: document.getElementById("slipActionButtons"),
    revalidateBtn: document.getElementById("revalidateBtn"),
    retrySlipBtn: document.getElementById("retrySlipBtn"),
    confirmBtn: document.getElementById("confirmBtn"),
    previewEmptyState: document.getElementById("previewEmptyState"),
    previewTableWrap: document.getElementById("previewTableWrap"),
    previewTableBody: document.getElementById("previewTableBody"),
    slipFooter: document.getElementById("slipFooter"),
    slipSummaryHint: document.getElementById("slipSummaryHint"),
    tabHistory: document.getElementById("tabHistory"),
    tabStock: document.getElementById("tabStock"),
    panelHistory: document.getElementById("panelHistory"),
    panelStock: document.getElementById("panelStock"),
    searchInput: document.getElementById("searchInput"),
    searchBtn: document.getElementById("searchBtn"),
    historyTableBody: document.getElementById("historyTableBody"),
    historyEmptyState: document.getElementById("historyEmptyState"),
    stockTableBody: document.getElementById("stockTableBody"),
    stockEmptyState: document.getElementById("stockEmptyState"),
    toggleMemoriesBtn: document.getElementById("toggleMemoriesBtn"),
    memoriesDrawer: document.getElementById("memoriesDrawer"),
    memoriesContent: document.getElementById("memoriesContent"),
    agentChatLog: document.getElementById("agentChatLog"),
    agentChatForm: document.getElementById("agentChatForm"),
    agentChatInput: document.getElementById("agentChatInput"),
    agentSendBtn: document.getElementById("agentSendBtn"),
  };

  function showBanner(message, tone = "info") {
    el.statusBanner.className = `status-banner ${tone}`;
    el.statusBannerMessage.textContent = message;
    el.statusBanner.classList.remove("hidden");
  }

  function hideBanner() {
    el.statusBanner.classList.add("hidden");
  }

  function formatTime(isoStr) {
    if (!isoStr) return "Never";
    const d = new Date(isoStr);
    if (Number.isNaN(d.getTime())) return isoStr;
    return d.toLocaleString();
  }

  function setBusy(isBusy, label) {
    state.busy = isBusy;
    el.syncNowBtn.disabled = isBusy;
    el.revalidateBtn.disabled = isBusy;
    el.retrySlipBtn.disabled = isBusy;
    el.reconcileAllBtn.disabled = isBusy;
    if (isBusy) {
      el.confirmBtn.disabled = true;
      if (label) el.ocrProgressText.textContent = label;
    } else if (state.activeSlip) {
      el.confirmBtn.disabled = !state.activeSlip.ready_to_confirm;
    }
  }

  async function apiFetch(url, options = {}) {
    const res = await fetch(url, options);
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      throw new Error(data.detail || data.message || `Request failed (${res.status})`);
    }
    return data;
  }

  async function loadDashboard(slipId = null) {
    const query = slipId ? `?slip_id=${encodeURIComponent(slipId)}` : "";
    const data = await apiFetch(`/api/dashboard${query}`);

    if (!data.sheets_configured) {
      el.sheetsStatusPill.className = "pill warn";
      el.sheetsStatusText.textContent = "Sheets Not Configured";
    } else if (data.sheets_connected) {
      el.sheetsStatusPill.className = "pill ok";
      el.sheetsStatusText.textContent = "Google Sheets Connected";
    } else {
      el.sheetsStatusPill.className = "pill warn";
      el.sheetsStatusText.textContent = "Sheet Needs Sync";
    }

    el.lastSyncText.textContent = formatTime(data.last_sync_time);
    el.reconcileAllBtn.classList.toggle("hidden", data.pending_sync_count <= 0);

    el.kpiExtracted.textContent = String(data.extracted_entries || 0);
    el.kpiTotalLabels.textContent = Number(data.total_labels_to_deduct || 0).toLocaleString();
    el.kpiProcessed.textContent = String(data.processed_entries || 0);
    el.kpiFailed.textContent = String(data.failed_entries || 0);
    el.kpiPendingSync.textContent = String(data.pending_sync_count || 0);
    el.kpiStockSummary.textContent = `${data.total_stock_rows || 0} batches (${Number(data.total_available_labels || 0).toLocaleString()} labels)`;

    renderRecentSlips(data.recent_slips || [], data.active_slip ? data.active_slip.slip_id : null);
    renderSlip(data.active_slip);

    if (state.activeTab === "history") {
      await loadHistory();
    } else {
      await loadStock();
    }
  }

  function renderRecentSlips(slips, activeId) {
    el.recentSlipsContainer.replaceChildren();
    if (!slips.length) return;

    const title = document.createElement("div");
    title.className = "kpi-label";
    title.textContent = "Recent Slips";
    el.recentSlipsContainer.appendChild(title);

    for (const s of slips.slice(0, 6)) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "slip-item-btn";
      btn.setAttribute("aria-current", s.slip_id === activeId ? "true" : "false");
      btn.addEventListener("click", () => loadDashboard(s.slip_id));

      const left = document.createElement("div");
      const strong = document.createElement("strong");
      strong.textContent = s.slip_id;
      const meta = document.createElement("div");
      meta.className = "kpi-sub";
      meta.textContent = `${s.total_entries} entries • ${s.total_labels} labels`;
      left.append(strong, meta);

      const badge = document.createElement("span");
      badge.className = `badge ${badgeClassForStatus(s.status)}`;
      badge.textContent = s.status;

      btn.append(left, badge);
      el.recentSlipsContainer.appendChild(btn);
    }
  }

  function badgeClassForStatus(status) {
    if (status === "VALID" || status === "COMPLETED" || status === "SYNCED" || status === "RECONCILED") {
      return "valid";
    }
    if (status === "NEEDS_VERIFICATION" || status === "NEEDS_REVIEW" || status === "PARTIAL_SYNC" || status === "PENDING_SYNC") {
      return "verify";
    }
    if (status === "UNMATCHED" || status === "INSUFFICIENT_STOCK" || status === "DUPLICATE_IN_SHEET" || status === "FAILED" || status === "SYNC_FAILED" || status === "CONFLICT") {
      return "error";
    }
    return "neutral";
  }

  function renderSlip(slip) {
    state.activeSlip = slip;
    state.editsByEntryId = {};

    if (!slip) {
      el.activeSlipMeta.textContent = "No slip loaded yet. Upload a paper slip to begin.";
      el.slipActionButtons.classList.add("hidden");
      el.previewTableWrap.classList.add("hidden");
      el.slipFooter.classList.add("hidden");
      el.previewEmptyState.classList.remove("hidden");
      return;
    }

    const locked = ["COMPLETED", "PROCESSING", "PARTIAL_SYNC", "SYNC_FAILED"].includes(slip.status);
    const needsRetry = ["PARTIAL_SYNC", "SYNC_FAILED"].includes(slip.status);

    el.activeSlipMeta.textContent = `Slip ${slip.slip_id} • Status: ${slip.status} • ${slip.total_entries} entries (${slip.total_labels.toLocaleString()} labels)`;
    el.slipActionButtons.classList.remove("hidden");
    el.revalidateBtn.classList.toggle("hidden", locked);
    el.confirmBtn.classList.toggle("hidden", locked);
    el.retrySlipBtn.classList.toggle("hidden", !needsRetry);
    el.confirmBtn.disabled = state.busy || !slip.ready_to_confirm;

    el.previewEmptyState.classList.add("hidden");
    el.previewTableWrap.classList.remove("hidden");
    el.slipFooter.classList.remove("hidden");
    el.slipSummaryHint.textContent = slip.messages && slip.messages.length ? slip.messages.join(" ") : "";

    el.previewTableBody.replaceChildren();
    for (const entry of slip.entries || []) {
      const tr = document.createElement("tr");

      // Order
      const tdOrder = document.createElement("td");
      tdOrder.textContent = `#${entry.seq_order}`;
      tr.appendChild(tdOrder);

      // Batch
      const tdBatch = document.createElement("td");
      if (!locked && entry.validation_status !== "VALID") {
        const inp = document.createElement("input");
        inp.type = "text";
        inp.className = "cell-input";
        inp.value = entry.matched_batch || entry.raw_batch || "";
        inp.setAttribute("aria-label", `Batch for order ${entry.seq_order}`);
        inp.addEventListener("input", () => recordEdit(entry.entry_id, { batch_number: inp.value }));
        tdBatch.appendChild(inp);
      } else {
        tdBatch.textContent = entry.matched_batch || entry.raw_batch || "—";
      }
      tr.appendChild(tdBatch);

      // Product
      const tdProd = document.createElement("td");
      if (!locked && entry.validation_status !== "VALID") {
        const inp = document.createElement("input");
        inp.type = "text";
        inp.className = "cell-input";
        inp.value = entry.matched_product || entry.raw_product || "";
        inp.setAttribute("aria-label", `Product for order ${entry.seq_order}`);
        inp.addEventListener("input", () => recordEdit(entry.entry_id, { product_name: inp.value }));
        tdProd.appendChild(inp);
      } else {
        tdProd.textContent = entry.matched_product || entry.raw_product || "—";
      }
      tr.appendChild(tdProd);

      // Available
      const tdAvail = document.createElement("td");
      tdAvail.className = "num";
      tdAvail.textContent = entry.available_before !== null && entry.available_before !== undefined
        ? Number(entry.available_before).toLocaleString()
        : "—";
      tr.appendChild(tdAvail);

      // Deduct Quantity
      const tdQty = document.createElement("td");
      tdQty.className = "num";
      if (!locked && (entry.validation_status === "NEEDS_VERIFICATION" || entry.validation_status === "INSUFFICIENT_STOCK" || entry.validation_status === "UNMATCHED")) {
        const inp = document.createElement("input");
        inp.type = "number";
        inp.min = "1";
        inp.className = "cell-input qty";
        inp.value = entry.requested_qty !== null && entry.requested_qty !== undefined ? String(entry.requested_qty) : "";
        inp.placeholder = entry.raw_quantity || "Qty";
        inp.setAttribute("aria-label", `Deduction quantity for order ${entry.seq_order}`);
        inp.addEventListener("input", () => {
          const val = parseInt(inp.value, 10);
          recordEdit(entry.entry_id, {
            quantity: Number.isFinite(val) && val > 0 ? val : null,
            verified: Number.isFinite(val) && val > 0,
          });
        });
        tdQty.appendChild(inp);
      } else {
        tdQty.textContent = entry.requested_qty !== null && entry.requested_qty !== undefined
          ? Number(entry.requested_qty).toLocaleString()
          : (entry.raw_quantity || "?");
      }
      tr.appendChild(tdQty);

      // Remaining
      const tdRem = document.createElement("td");
      tdRem.className = "num";
      tdRem.textContent = entry.remaining_after !== null && entry.remaining_after !== undefined
        ? Number(entry.remaining_after).toLocaleString()
        : "—";
      tr.appendChild(tdRem);

      // Status + candidate quick-fixes
      const tdStatus = document.createElement("td");
      const badge = document.createElement("span");
      const displayStatus = locked ? entry.execution_status : entry.validation_status;
      badge.className = `badge ${badgeClassForStatus(displayStatus)}`;
      badge.textContent = displayStatus;
      tdStatus.appendChild(badge);

      const msgDiv = document.createElement("div");
      msgDiv.className = "kpi-sub";
      msgDiv.textContent = entry.sync_error || entry.validation_message || "";
      tdStatus.appendChild(msgDiv);

      if (!locked && entry.candidates && entry.candidates.length) {
        const candRow = document.createElement("div");
        candRow.className = "candidate-row";
        for (const c of entry.candidates.slice(0, 3)) {
          const cBtn = document.createElement("button");
          cBtn.type = "button";
          cBtn.className = "candidate-chip";
          cBtn.textContent = `Use ${c.batch_id} / ${c.product_name} (${c.available_labels})`;
          cBtn.addEventListener("click", async () => {
            await applySingleEditAndRevalidate(entry.entry_id, {
              batch_number: c.batch_id,
              product_name: c.product_name,
            });
          });
          candRow.appendChild(cBtn);
        }
        tdStatus.appendChild(candRow);
      }

      tr.appendChild(tdStatus);
      el.previewTableBody.appendChild(tr);
    }
  }

  function recordEdit(entryId, patch) {
    state.editsByEntryId[entryId] = {
      entry_id: entryId,
      ...(state.editsByEntryId[entryId] || {}),
      ...patch,
    };
    el.slipSummaryHint.textContent = "Edits pending — click Validate & Preview before confirming.";
    el.confirmBtn.disabled = true;
  }

  async function applySingleEditAndRevalidate(entryId, patch) {
    if (!state.activeSlip) return;
    recordEdit(entryId, patch);
    await revalidateActiveSlip();
  }

  async function revalidateActiveSlip() {
    if (!state.activeSlip) return;
    const edits = Object.values(state.editsByEntryId);
    setBusy(true);
    try {
      const updated = await apiFetch(`/api/slips/${encodeURIComponent(state.activeSlip.slip_id)}/validate`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ entries: edits }),
      });
      await loadDashboard(updated.slip_id);
      const tone = updated.ready_to_confirm ? "success" : "warning";
      showBanner(updated.messages.join(" "), tone);
    } catch (err) {
      showBanner(err.message, "error");
    } finally {
      setBusy(false);
    }
  }

  async function confirmActiveSlip() {
    if (!state.activeSlip) return;
    const edits = Object.values(state.editsByEntryId);
    setBusy(true, "Committing...");
    try {
      const res = await apiFetch(`/api/slips/${encodeURIComponent(state.activeSlip.slip_id)}/confirm`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ entries: edits.length ? edits : null }),
      });
      await loadDashboard(res.slip_id);
      showBanner(res.messages.join(" "), res.success ? "success" : "warning");
    } catch (err) {
      showBanner(err.message, "error");
      await loadDashboard(state.activeSlip.slip_id).catch((e) => console.warn("Dashboard reload failed:", e));
    } finally {
      setBusy(false, "Ready");
    }
  }

  async function retrySync(slipId = null) {
    setBusy(true, "Reconciling...");
    try {
      const url = slipId
        ? `/api/slips/${encodeURIComponent(slipId)}/retry-sync`
        : "/api/sync/reconcile";
      const res = await apiFetch(url, { method: "POST" });
      await loadDashboard(slipId || (state.activeSlip ? state.activeSlip.slip_id : null));
      showBanner(res.message || "Reconciliation complete.", res.success ? "success" : "warning");
    } catch (err) {
      showBanner(err.message, "error");
    } finally {
      setBusy(false, "Ready");
    }
  }

  async function syncSheetNow() {
    setBusy(true, "Syncing...");
    try {
      const res = await apiFetch("/api/sync?force=true", { method: "POST" });
      await loadDashboard(state.activeSlip ? state.activeSlip.slip_id : null);
      showBanner(res.message, res.synced ? "success" : "warning");
    } catch (err) {
      showBanner(err.message, "error");
    } finally {
      setBusy(false, "Ready");
    }
  }

  async function handleFileUpload(file) {
    if (!file || state.busy) return;
    const reader = new FileReader();
    reader.onload = () => {
      el.imagePreviewImg.src = reader.result;
      el.imageFileName.textContent = file.name || "slip.jpg";
      el.imagePreviewBox.classList.remove("hidden");
    };
    reader.readAsDataURL(file);

    const form = new FormData();
    form.append("file", file);

    setBusy(true, "Reading slip with AI...");
    showBanner("Reading paper slip and matching batches...", "info");
    try {
      const slip = await apiFetch("/api/slips/upload", {
        method: "POST",
        body: form,
      });
      await loadDashboard(slip.slip_id);
      showBanner(slip.messages.join(" "), slip.ready_to_confirm ? "success" : "warning");
      el.ocrProgressText.textContent = slip.ready_to_confirm ? "Matched" : "Review Needed";
    } catch (err) {
      el.ocrProgressText.textContent = "Error";
      showBanner(err.message, "error");
    } finally {
      el.fileInput.value = "";
      el.cameraInput.value = "";
      setBusy(false);
    }
  }

  async function loadHistory() {
    const q = el.searchInput.value.trim();
    const data = await apiFetch(`/api/history?q=${encodeURIComponent(q)}`);
    el.historyTableBody.replaceChildren();
    const items = data.items || [];
    el.historyEmptyState.classList.toggle("hidden", items.length > 0);

    for (const row of items) {
      const tr = document.createElement("tr");
      const cells = [
        row.slip_id,
        `#${row.seq_order}`,
        row.batch_id,
        row.product_name,
        Number(row.quantity_deducted).toLocaleString(),
        Number(row.available_before).toLocaleString(),
        Number(row.remaining_after).toLocaleString(),
      ];
      cells.forEach((val, idx) => {
        const td = document.createElement("td");
        if (idx >= 4) td.className = "num";
        td.textContent = String(val);
        tr.appendChild(td);
      });

      const tdStatus = document.createElement("td");
      const badge = document.createElement("span");
      badge.className = `badge ${badgeClassForStatus(row.sync_status)}`;
      badge.textContent = row.sync_status;
      tdStatus.appendChild(badge);
      if (row.sync_error) {
        const errDiv = document.createElement("div");
        errDiv.className = "kpi-sub";
        errDiv.textContent = row.sync_error;
        tdStatus.appendChild(errDiv);
      }
      tr.appendChild(tdStatus);

      const tdTime = document.createElement("td");
      tdTime.textContent = formatTime(row.created_at);
      tr.appendChild(tdTime);

      el.historyTableBody.appendChild(tr);
    }
  }

  async function loadStock() {
    const q = el.searchInput.value.trim();
    const data = await apiFetch(`/api/stock?q=${encodeURIComponent(q)}`);
    el.stockTableBody.replaceChildren();
    const items = data.items || [];
    el.stockEmptyState.classList.toggle("hidden", items.length > 0);

    for (const row of items) {
      const tr = document.createElement("tr");
      const tdBatch = document.createElement("td");
      tdBatch.textContent = row.batch_id;
      const tdProd = document.createElement("td");
      tdProd.textContent = row.product_name;
      const tdQty = document.createElement("td");
      tdQty.className = "num";
      tdQty.textContent = Number(row.available_labels).toLocaleString();
      const tdCell = document.createElement("td");
      tdCell.textContent = row.sheet_cell_a1;
      const tdTime = document.createElement("td");
      tdTime.textContent = formatTime(row.synced_at);

      tr.append(tdBatch, tdProd, tdQty, tdCell, tdTime);
      el.stockTableBody.appendChild(tr);
    }
  }

  function switchTab(tabName) {
    state.activeTab = tabName;
    const isHistory = tabName === "history";
    el.tabHistory.setAttribute("aria-selected", String(isHistory));
    el.tabStock.setAttribute("aria-selected", String(!isHistory));
    el.panelHistory.classList.toggle("hidden", !isHistory);
    el.panelStock.classList.toggle("hidden", isHistory);
    if (isHistory) {
      loadHistory().catch((e) => showBanner(e.message, "error"));
    } else {
      loadStock().catch((e) => showBanner(e.message, "error"));
    }
  }

  // Event bindings
  el.dismissBannerBtn.addEventListener("click", hideBanner);
  el.syncNowBtn.addEventListener("click", syncSheetNow);
  el.reconcileAllBtn.addEventListener("click", () => retrySync(null));
  el.revalidateBtn.addEventListener("click", revalidateActiveSlip);
  el.confirmBtn.addEventListener("click", confirmActiveSlip);
  el.retrySlipBtn.addEventListener("click", () => {
    if (state.activeSlip) retrySync(state.activeSlip.slip_id);
  });

  el.fileInput.addEventListener("change", (e) => handleFileUpload(e.target.files[0]));
  el.cameraInput.addEventListener("change", (e) => handleFileUpload(e.target.files[0]));

  ["dragenter", "dragover"].forEach((evt) => {
    el.dropzone.addEventListener(evt, (e) => {
      e.preventDefault();
      el.dropzone.classList.add("dragover");
    });
  });
  ["dragleave", "drop"].forEach((evt) => {
    el.dropzone.addEventListener(evt, (e) => {
      e.preventDefault();
      el.dropzone.classList.remove("dragover");
    });
  });
  el.dropzone.addEventListener("drop", (e) => {
    const file = e.dataTransfer && e.dataTransfer.files && e.dataTransfer.files[0];
    if (file) handleFileUpload(file);
  });

  // Keyboard support on styled <label role="button"> controls
  document.querySelectorAll('label[role="button"]').forEach((lbl) => {
    lbl.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        const targetId = lbl.getAttribute("for");
        if (targetId) document.getElementById(targetId).click();
      }
    });
  });

  el.tabHistory.addEventListener("click", () => switchTab("history"));
  el.tabStock.addEventListener("click", () => switchTab("stock"));
  el.searchBtn.addEventListener("click", () => {
    if (state.activeTab === "history") loadHistory();
    else loadStock();
  });
  el.searchInput.addEventListener("keydown", (e) => {
    if (e.key === "Enter") {
      if (state.activeTab === "history") loadHistory();
      else loadStock();
    }
  });

  function appendAgentMsg(role, text, meta = null) {
    const empty = el.agentChatLog.querySelector(".empty-state");
    if (empty) empty.remove();
    const wrap = document.createElement("div");
    wrap.className = `agent-msg ${role}`;
    const body = document.createElement("div");
    body.textContent = text;
    wrap.appendChild(body);
    if (meta) {
      const metaRow = document.createElement("div");
      metaRow.className = "agent-msg-meta";
      const badge = document.createElement("span");
      badge.className = `badge ${meta.verified ? "valid" : "verify"}`;
      badge.textContent = meta.self_corrected
        ? "Verified (Self-Corrected)"
        : (meta.verified ? `Verified (${Math.round((meta.confidence || 1) * 100)}%)` : "Unverified");
      metaRow.appendChild(badge);
      if (meta.tools_used && meta.tools_used.length) {
        const tools = document.createElement("span");
        tools.textContent = `Tools: ${meta.tools_used.join(", ")}`;
        metaRow.appendChild(tools);
      }
      wrap.appendChild(metaRow);
    }
    el.agentChatLog.appendChild(wrap);
    el.agentChatLog.scrollTop = el.agentChatLog.scrollHeight;
  }

  async function refreshAgentMemories() {
    const data = await apiFetch("/api/agent/memories");
    const sem = data.semantic || [];
    const ep = data.episodic || [];
    el.memoriesContent.replaceChildren();
    const semTitle = document.createElement("strong");
    semTitle.textContent = `Semantic Facts (${sem.length}) • Recent Episodes (${ep.length})`;
    el.memoriesContent.appendChild(semTitle);
    const list = document.createElement("ul");
    for (const m of sem.slice(0, 8)) {
      const li = document.createElement("li");
      li.textContent = `[${m.category}] ${m.mem_key}: ${m.mem_value}`;
      list.appendChild(li);
    }
    for (const e of ep.slice(0, 5)) {
      const li = document.createElement("li");
      li.textContent = `[Episode ${e.event_type}] ${e.summary}`;
      list.appendChild(li);
    }
    if (!sem.length && !ep.length) {
      const empty = document.createElement("div");
      empty.textContent = "No cognitive memories stored yet.";
      el.memoriesContent.appendChild(empty);
    } else {
      el.memoriesContent.appendChild(list);
    }
  }

  el.toggleMemoriesBtn.addEventListener("click", async () => {
    const isHidden = el.memoriesDrawer.classList.contains("hidden");
    el.memoriesDrawer.classList.toggle("hidden", !isHidden);
    if (isHidden) {
      await refreshAgentMemories().catch((err) => {
        el.memoriesContent.textContent = err.message;
      });
    }
  });

  el.agentChatForm.addEventListener("submit", async (e) => {
    e.preventDefault();
    const q = el.agentChatInput.value.trim();
    if (!q) return;
    el.agentChatInput.value = "";
    appendAgentMsg("user", q);
    el.agentSendBtn.disabled = true;
    try {
      const res = await apiFetch("/api/agent/chat", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ session_id: "web_ops", message: q }),
      });
      appendAgentMsg("assistant", res.answer, res);
      if (!el.memoriesDrawer.classList.contains("hidden")) {
        refreshAgentMemories().catch((e) => console.warn("Memories refresh failed:", e));
      }
    } catch (err) {
      appendAgentMsg("assistant", `Error: ${err.message}`, { verified: false, confidence: 0 });
    } finally {
      el.agentSendBtn.disabled = false;
    }
  });

  loadDashboard().catch((err) => showBanner(err.message, "error"));
})();
