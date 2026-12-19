(() => {
  const state = {
    project: null,
    filter: "all",
    search: "",
    viewMode: "original",
    exportedInfo: null,
    activeSegId: null,
    reanalyzeTimer: null,
    undoStack: [],
    redoStack: [],
    bestHwEncoder: "libx264",
  };

  const els = {
    historySelect: document.getElementById("historySelect"),
    deleteProjectBtn: document.getElementById("deleteProjectBtn"),
    sampleSelect: document.getElementById("sampleSelect"),
    loadSampleBtn: document.getElementById("loadSampleBtn"),
    fileInput: document.getElementById("fileInput"),
    fileLabel: document.querySelector(".file-label"),
    uploadBtn: document.getElementById("uploadBtn"),
    computeSelect: document.getElementById("computeSelect"),
    batchedCheck: document.getElementById("batchedCheck"),
    gpuBadge: document.getElementById("gpuBadge"),
    videoPlayer: document.getElementById("videoPlayer"),
    subtitleOverlay: document.getElementById("subtitleOverlay"),
    liveSubCheck: document.getElementById("liveSubCheck"),
    viewOriginalBtn: document.getElementById("viewOriginalBtn"),
    viewExportedBtn: document.getElementById("viewExportedBtn"),
    skipDeletedCheck: document.getElementById("skipDeletedCheck"),
    emptyOverlay: document.getElementById("emptyOverlay"),
    loadingOverlay: document.getElementById("loadingOverlay"),
    loadingText: document.getElementById("loadingText"),
    timelineCanvas: document.getElementById("timelineCanvas"),
    timelineTooltip: document.getElementById("timelineTooltip"),
    timeReadout: document.getElementById("timeReadout"),
    kpiDuration: document.getElementById("kpiDuration"),
    kpiSaved: document.getElementById("kpiSaved"),
    kpiSpeed: document.getElementById("kpiSpeed"),
    kpiEngine: document.getElementById("kpiEngine"),
    kpiCutCounts: document.getElementById("kpiCutCounts"),
    kpiCutDetail: document.getElementById("kpiCutDetail"),
    kpiClicks: document.getElementById("kpiClicks"),
    kpiClickSub: document.getElementById("kpiClickSub"),
    enableSilenceCheck: document.getElementById("enableSilenceCheck"),
    silenceSlider: document.getElementById("silenceSlider"),
    silenceVal: document.getElementById("silenceVal"),
    enableFillerCheck: document.getElementById("enableFillerCheck"),
    customFillersInput: document.getElementById("customFillersInput"),
    enableRepeatCheck: document.getElementById("enableRepeatCheck"),
    repeatSlider: document.getElementById("repeatSlider"),
    repeatVal: document.getElementById("repeatVal"),
    resetRulesBtn: document.getElementById("resetRulesBtn"),
    undoBtn: document.getElementById("undoBtn"),
    redoBtn: document.getElementById("redoBtn"),
    keepAllBtn: document.getElementById("keepAllBtn"),
    applyAutoBtn: document.getElementById("applyAutoBtn"),
    filterTabs: document.getElementById("filterTabs"),
    searchInput: document.getElementById("searchInput"),
    segmentList: document.getElementById("segmentList"),
    nvencCheck: document.getElementById("nvencCheck"),
    hwEncodeLabel: document.getElementById("hwEncodeLabel"),
    normalizeAudioCheck: document.getElementById("normalizeAudioCheck"),
    audioFadeCheck: document.getElementById("audioFadeCheck"),
    burnSubCheck: document.getElementById("burnSubCheck"),
    stripPunctCheck: document.getElementById("stripPunctCheck"),
    subtitleStyleSelect: document.getElementById("subtitleStyleSelect"),
    exportBtn: document.getElementById("exportBtn"),
    exportResult: document.getElementById("exportResult"),
    openBenchmarkBtn: document.getElementById("openBenchmarkBtn"),
    closeBenchmarkBtn: document.getElementById("closeBenchmarkBtn"),
    benchmarkModal: document.getElementById("benchmarkModal"),
    benchmarkBody: document.getElementById("benchmarkBody"),
  };

  function fmtSec(sec) {
    const val = Math.max(0, Number(sec) || 0);
    const m = Math.floor(val / 60);
    const s = (val % 60).toFixed(1).padStart(4, "0");
    return `${String(m).padStart(2, "0")}:${s}`;
  }

  function setLoading(flag, text) {
    if (text) els.loadingText.textContent = text;
    els.loadingOverlay.classList.toggle("hidden", !flag);
  }

  function snapshotSegments() {
    if (!state.project) return [];
    return state.project.segments.map((s) => ({
      id: s.id,
      keep: s.keep,
      text: s.text,
    }));
  }

  function updateUndoButtons() {
    els.undoBtn.disabled = state.undoStack.length === 0;
    els.redoBtn.disabled = state.redoStack.length === 0;
  }

  function pushUndoSnapshot() {
    if (!state.project) return;
    state.undoStack.push(snapshotSegments());
    if (state.undoStack.length > 40) state.undoStack.shift();
    state.redoStack = [];
    updateUndoButtons();
  }

  async function refreshHistoryProjects() {
    try {
      const res = await fetch("/api/projects");
      if (!res.ok) return;
      const data = await res.json();
      const currentPid = state.project?.project_id || "";
      els.historySelect.innerHTML = '<option value="">历史项目...</option>';
      (data.projects || []).forEach((item) => {
        const opt = document.createElement("option");
        opt.value = item.project_id;
        opt.textContent = `${item.filename} (${item.kept_duration.toFixed(1)}s/${item.duration.toFixed(1)}s)`;
        if (item.project_id === currentPid) opt.selected = true;
        els.historySelect.appendChild(opt);
      });
    } catch (err) {
      console.error(err);
    }
  }

  async function initHealthAndSamples() {
    try {
      const [hRes, sRes] = await Promise.all([
        fetch("/api/health"),
        fetch("/api/samples"),
        refreshHistoryProjects(),
      ]);
      if (hRes.ok) {
        const h = await hRes.json();
        state.bestHwEncoder = h.best_hw_encoder || "libx264";
        const encTag = h.hw_encoder_available
          ? `硬件编码 ${state.bestHwEncoder}`
          : "CPU编码 libx264";
        els.gpuBadge.textContent = `${h.gpu_name} · ${encTag}`;
        els.hwEncodeLabel.textContent = h.hw_encoder_available
          ? `硬件加速导出 (${state.bestHwEncoder})`
          : "软件导出 (libx264)";
      }
      if (sRes.ok) {
        const s = await sRes.json();
        els.sampleSelect.innerHTML = "";
        if (!s.samples || s.samples.length === 0) {
          els.sampleSelect.innerHTML = '<option value="">工作区暂无示例视频</option>';
        } else {
          s.samples.forEach((item) => {
            const opt = document.createElement("option");
            opt.value = item.path;
            opt.textContent = item.label;
            els.sampleSelect.appendChild(opt);
          });
        }
      }
    } catch (err) {
      els.gpuBadge.textContent = "后端连接异常";
      console.error(err);
    }
  }

  function renderExportResult(data) {
    if (!data || !data.files) {
      els.exportResult.classList.add("hidden");
      return;
    }
    const sizeMb = (data.file_size_bytes / (1024 * 1024)).toFixed(2);
    const zipBtn = data.zip_url
      ? `<a class="dl-link dl-link-zip" href="${data.zip_url}" download>打包 ZIP</a>`
      : "";
    els.exportResult.innerHTML = `
      <span class="status-pill">${data.encoder_used} · ${data.elapsed_sec}s · ${data.output_duration_sec}s (${sizeMb} MB)</span>
      <a class="dl-link" href="${data.files.mp4}" download>下载 MP4</a>
      <a class="dl-link" href="${data.files.srt}" download>SRT 字幕</a>
      <a class="dl-link" href="${data.files.ass}" download>ASS 字幕</a>
      <a class="dl-link" href="${data.files.md}" download>AutoCut .md</a>
      <a class="dl-link" href="${data.files.edl}" download>EDL JSON</a>
      <a class="dl-link" href="${data.files.xml}" download>Premiere XML</a>
      ${zipBtn}
    `;
    els.exportResult.classList.remove("hidden");
  }

  function applyLoadedProject(data) {
    state.project = data;
    state.exportedInfo = data.last_export || null;
    state.activeSegId = data.segments?.[0]?.id ?? null;
    state.undoStack = [];
    state.redoStack = [];
    updateUndoButtons();

    state.viewMode = "original";
    els.viewOriginalBtn.classList.add("active");
    els.viewExportedBtn.classList.remove("active");
    els.viewExportedBtn.disabled = !state.exportedInfo;
    els.deleteProjectBtn.disabled = false;
    renderExportResult(state.exportedInfo);
    els.emptyOverlay.classList.add("hidden");
    els.exportBtn.disabled = false;

    els.videoPlayer.src = `/api/projects/${data.project_id}/media`;
    syncControlsFromConfig(data.config);
    renderAll();
    updateLiveSubtitleOverlay(0);
    refreshHistoryProjects();
  }

  async function loadProject(formData) {
    setLoading(true, "正在执行单次解码、Silero VAD 与 Faster-Whisper 转录...");
    try {
      const res = await fetch("/api/projects/load", { method: "POST", body: formData });
      if (!res.ok) {
        const err = await res.json().catch(() => ({}));
        throw new Error(err.detail || `HTTP ${res.status}`);
      }
      const data = await res.json();
      applyLoadedProject(data);
    } catch (err) {
      alert(`加载失败: ${err.message}`);
    } finally {
      setLoading(false);
    }
  }

  async function restoreProjectById(pid) {
    if (!pid) return;
    setLoading(true, "正在恢复历史项目...");
    try {
      const res = await fetch(`/api/projects/${pid}`);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const data = await res.json();
      applyLoadedProject(data);
    } catch (err) {
      alert(`恢复历史项目失败: ${err.message}`);
    } finally {
      setLoading(false);
    }
  }

  function syncControlsFromConfig(cfg) {
    els.enableSilenceCheck.checked = cfg.enable_silence_cut;
    els.silenceSlider.value = cfg.silence_threshold_sec;
    els.silenceVal.textContent = `${Number(cfg.silence_threshold_sec).toFixed(1)}s`;
    els.enableFillerCheck.checked = cfg.enable_filler_cut;
    els.customFillersInput.value = (cfg.custom_fillers || []).join(", ");
    els.enableRepeatCheck.checked = cfg.enable_repeat_cut;
    els.repeatSlider.value = cfg.repeat_similarity;
    els.repeatVal.textContent = `${Math.round(cfg.repeat_similarity * 100)}%`;
  }

  function parseCustomFillers() {
    return els.customFillersInput.value
      .split(/[,，、\s]+/)
      .map((s) => s.trim())
      .filter(Boolean);
  }

  function renderKPIs() {
    const p = state.project;
    if (!p) return;
    const st = p.stats;
    const m = p.transcribe_metrics || {};

    els.kpiDuration.textContent = `${st.original_duration.toFixed(1)}s → ${st.kept_duration.toFixed(1)}s`;
    els.kpiSaved.textContent = `精简 ${st.removed_duration.toFixed(1)}s（占比 ${(st.saved_ratio * 100).toFixed(1)}%）`;

    els.kpiSpeed.textContent = `${m.total_sec ?? "--"}s（转录 ${m.transcribe_sec ?? "--"}s）`;
    els.kpiEngine.textContent = `VAD ${m.vad_segments_count ?? 0} 段 · ${m.compute_type || "float16"}${m.batched ? " · Batched" : ""}`;

    const totalCut = st.cut_silence_count + st.cut_filler_count + st.cut_repeat_count;
    els.kpiCutCounts.textContent = `${totalCut} 段 / 共 ${st.total_segments} 段`;
    els.kpiCutDetail.textContent = `静音 ${st.cut_silence_count} · 口癖 ${st.cut_filler_count} · 重录 ${st.cut_repeat_count}`;

    els.kpiClicks.textContent = `${st.upstream_manual_clicks} 步 → ${st.pro_manual_clicks} 步`;
    els.kpiClickSub.textContent = `按本次分段估算减少 ${(st.click_reduction_ratio * 100).toFixed(1)}%`;
  }

  function segmentColor(seg) {
    if (seg.keep) return "#22c55e";
    if (seg.tags.includes("repeat")) return "#ef4444";
    if (seg.tags.includes("filler")) return "#f59e0b";
    if (seg.tags.includes("silence") || seg.kind === "silence") return "#64748b";
    return "#3b82f6";
  }

  function renderTimeline() {
    const canvas = els.timelineCanvas;
    const ctx = canvas.getContext("2d");
    const rect = canvas.getBoundingClientRect();
    const dpr = window.devicePixelRatio || 1;
    const w = Math.max(300, Math.floor(rect.width * dpr));
    const h = Math.max(80, Math.floor(rect.height * dpr));
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
    }

    ctx.clearRect(0, 0, w, h);
    ctx.fillStyle = "#070b12";
    ctx.fillRect(0, 0, w, h);

    const p = state.project;
    if (!p || !p.video.duration) return;
    const isExported = state.viewMode === "exported" && state.exportedInfo && state.exportedInfo.output_duration_sec > 0;
    const dur = isExported ? Number(state.exportedInfo.output_duration_sec) : p.video.duration;

    const stripH = Math.round(h * 0.24);
    const waveH = h - stripH - 4;
    if (isExported) {
      const subs = state.exportedInfo.remapped_subtitles || [];
      ctx.fillStyle = "#16a34a";
      ctx.globalAlpha = 0.22;
      ctx.fillRect(0, 0, w, waveH);
      ctx.globalAlpha = 0.85;
      subs.forEach((sub) => {
        const x1 = (sub.start / dur) * w;
        const x2 = Math.max(x1 + 2, (sub.end / dur) * w);
        ctx.fillStyle = "#22c55e";
        ctx.fillRect(x1, h - stripH, x2 - x1, stripH);
      });
      ctx.globalAlpha = 1.0;
    } else {
      p.segments.forEach((seg) => {
        const x1 = (seg.start / dur) * w;
        const x2 = Math.max(x1 + 2, (seg.end / dur) * w);
        ctx.fillStyle = segmentColor(seg);
        ctx.globalAlpha = seg.keep ? 0.85 : 0.65;
        ctx.fillRect(x1, h - stripH, x2 - x1, stripH);

        ctx.globalAlpha = seg.keep ? 0.14 : 0.22;
        ctx.fillRect(x1, 0, x2 - x1, waveH);
      });
      ctx.globalAlpha = 1.0;

      const peaks = p.waveform_peaks || [];
      if (peaks.length > 0) {
        const barW = w / peaks.length;
        const midY = waveH / 2;
        peaks.forEach((val, idx) => {
          const t = ((idx + 0.5) / peaks.length) * dur;
          const owner = p.segments.find((s) => t >= s.start && t <= s.end);
          ctx.fillStyle = owner ? segmentColor(owner) : "#475569";
          const amp = Math.max(2, val * (waveH * 0.82));
          ctx.fillRect(idx * barW, midY - amp / 2, Math.max(1, barW - 0.6), amp);
        });
      }
    }

    const curTime = els.videoPlayer.currentTime || 0;
    const playX = Math.min(w, Math.max(0, (curTime / dur) * w));
    ctx.strokeStyle = "#ffffff";
    ctx.lineWidth = Math.max(1.5, dpr);
    ctx.beginPath();
    ctx.moveTo(playX, 0);
    ctx.lineTo(playX, h);
    ctx.stroke();

    els.timeReadout.textContent = `${fmtSec(curTime)} / ${fmtSec(dur)}`;
  }

  function segBadgeMeta(seg) {
    if (seg.keep && seg.auto_keep) return { cls: "badge-keep", label: "保留" };
    if (seg.keep && !seg.auto_keep) return { cls: "badge-manual", label: "手动保留" };
    if (seg.tags.includes("repeat")) return { cls: "badge-repeat", label: "重录" };
    if (seg.tags.includes("filler")) return { cls: "badge-filler", label: "口癖" };
    if (seg.tags.includes("silence") || seg.kind === "silence") return { cls: "badge-silence", label: "静音" };
    return { cls: "badge-manual", label: "手动剔除" };
  }

  function segItemClass(seg) {
    if (seg.keep) return "keep";
    if (seg.tags.includes("repeat")) return "cut-repeat";
    if (seg.tags.includes("filler")) return "cut-filler";
    return "cut-silence";
  }

  function getFilteredSegments() {
    const p = state.project;
    if (!p) return [];
    const query = state.search.trim().toLowerCase();
    return p.segments.filter((seg) => {
      if (state.filter === "keep" && !seg.keep) return false;
      if (state.filter === "silence" && !seg.tags.includes("silence") && seg.kind !== "silence") return false;
      if (state.filter === "filler" && !seg.tags.includes("filler")) return false;
      if (state.filter === "repeat" && !seg.tags.includes("repeat")) return false;
      if (query && !seg.text.toLowerCase().includes(query)) return false;
      return true;
    });
  }

  function renderSegmentList() {
    const p = state.project;
    if (!p) return;

    const filtered = getFilteredSegments();
    if (filtered.length === 0) {
      els.segmentList.innerHTML = '<div class="empty-list">当前筛选条件下无片段</div>';
      return;
    }

    els.segmentList.innerHTML = "";
    filtered.forEach((seg) => {
      const item = document.createElement("div");
      item.className = `seg-item ${segItemClass(seg)}${state.activeSegId === seg.id ? " active" : ""}`;
      item.dataset.segId = String(seg.id);

      const top = document.createElement("div");
      top.className = "seg-top";

      const cb = document.createElement("input");
      cb.type = "checkbox";
      cb.checked = seg.keep;
      cb.title = "勾选保留此片段";
      cb.addEventListener("click", (ev) => ev.stopPropagation());
      cb.addEventListener("change", () => patchSegments([{ id: seg.id, keep: cb.checked }]));

      const idSpan = document.createElement("strong");
      idSpan.textContent = `#${seg.id}`;

      const timeSpan = document.createElement("span");
      timeSpan.className = "seg-time";
      timeSpan.textContent = `${fmtSec(seg.start)} → ${fmtSec(seg.end)}`;

      const badgeMeta = segBadgeMeta(seg);
      const badge = document.createElement("span");
      badge.className = `seg-badge ${badgeMeta.cls}`;
      badge.textContent = badgeMeta.label;

      const reason = document.createElement("span");
      reason.className = "seg-reason";
      reason.textContent = seg.reason || "";

      const nudgeWrap = document.createElement("span");
      nudgeWrap.className = "seg-nudge-group";
      const nudges = [
        { label: "起-0.1", ds: -0.1, de: 0 },
        { label: "起+0.1", ds: 0.1, de: 0 },
        { label: "终-0.1", ds: 0, de: -0.1 },
        { label: "终+0.1", ds: 0, de: 0.1 },
      ];
      nudges.forEach((cfg) => {
        const nb = document.createElement("button");
        nb.type = "button";
        nb.className = "seg-nudge-btn";
        nb.textContent = cfg.label;
        nb.title = "微调片段起止时间 (±0.1s)";
        nb.addEventListener("click", (ev) => {
          ev.stopPropagation();
          const maxDur = p.video.duration || 1e9;
          const ns = Math.max(0, Math.min(maxDur, Number((seg.start + cfg.ds).toFixed(3))));
          const ne = Math.max(0, Math.min(maxDur, Number((seg.end + cfg.de).toFixed(3))));
          if (ne - ns >= 0.08) {
            patchSegments([{ id: seg.id, start: ns, end: ne }]);
          }
        });
        nudgeWrap.appendChild(nb);
      });

      top.append(cb, idSpan, timeSpan, badge, reason, nudgeWrap);

      const input = document.createElement("input");
      input.type = "text";
      input.className = "seg-text-input";
      input.value = seg.text;
      input.readOnly = seg.kind === "silence";
      input.addEventListener("click", (ev) => ev.stopPropagation());
      input.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter") {
          ev.preventDefault();
          input.blur();
        }
      });
      input.addEventListener("change", () => {
        if (input.value !== seg.text) {
          patchSegments([{ id: seg.id, text: input.value }]);
        }
      });

      item.addEventListener("click", () => {
        highlightActiveSegment(seg.id, false);
        if (state.viewMode !== "original") {
          switchPlayerMode("original");
        }
        els.videoPlayer.currentTime = seg.start + 0.01;
        els.videoPlayer.play().catch(() => {});
      });

      item.append(top, input);
      els.segmentList.appendChild(item);
    });
  }

  function highlightActiveSegment(segId, scroll = true) {
    state.activeSegId = segId;
    document.querySelectorAll(".seg-item.active").forEach((el) => el.classList.remove("active"));
    const target = document.querySelector(`.seg-item[data-seg-id="${segId}"]`);
    if (target) {
      target.classList.add("active");
      if (scroll) target.scrollIntoView({ block: "nearest", behavior: "smooth" });
    }
  }

  function updateLiveSubtitleOverlay(curTime) {
    const p = state.project;
    if (!p || !els.liveSubCheck.checked) {
      els.subtitleOverlay.classList.add("hidden");
      return;
    }
    if (state.viewMode === "exported" && state.exportedInfo) {
      if (state.exportedInfo.burn_subtitles) {
        els.subtitleOverlay.classList.add("hidden");
        return;
      }
      const sub = (state.exportedInfo.remapped_subtitles || []).find(
        (s) => curTime >= s.start && curTime < s.end
      );
      if (!sub || !String(sub.text || "").trim()) {
        els.subtitleOverlay.classList.add("hidden");
        return;
      }
      els.subtitleOverlay.textContent = String(sub.text).trim();
      els.subtitleOverlay.classList.remove("hidden");
      return;
    }
    const seg = p.segments.find((s) => curTime >= s.start && curTime < s.end);
    if (!seg || !seg.keep || seg.kind !== "speech" || !seg.text.trim()) {
      els.subtitleOverlay.classList.add("hidden");
      return;
    }
    els.subtitleOverlay.textContent = seg.text.trim();
    els.subtitleOverlay.classList.remove("hidden");
  }

  function renderAll() {
    renderKPIs();
    renderTimeline();
    renderSegmentList();
    updateLiveSubtitleOverlay(els.videoPlayer.currentTime || 0);
  }

  async function patchSegments(updates, recordUndo = true) {
    if (!state.project || !updates.length) return;
    if (recordUndo) pushUndoSnapshot();
    try {
      const res = await fetch(`/api/projects/${state.project.project_id}/segments`, {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ updates }),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      state.project = await res.json();
      renderAll();
    } catch (err) {
      alert(`更新片段失败: ${err.message}`);
    }
  }

  async function applySnapshot(targetSnap) {
    const updates = targetSnap.map((s) => ({ id: s.id, keep: s.keep, text: s.text }));
    await patchSegments(updates, false);
  }

  async function undo() {
    if (!state.project || state.undoStack.length === 0) return;
    state.redoStack.push(snapshotSegments());
    const prev = state.undoStack.pop();
    updateUndoButtons();
    await applySnapshot(prev);
  }

  async function redo() {
    if (!state.project || state.redoStack.length === 0) return;
    state.undoStack.push(snapshotSegments());
    const next = state.redoStack.pop();
    updateUndoButtons();
    await applySnapshot(next);
  }

  async function batchAction(action) {
    if (!state.project) return;
    pushUndoSnapshot();
    try {
      const res = await fetch(`/api/projects/${state.project.project_id}/segments/batch`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ action }),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      state.project = await res.json();
      renderAll();
    } catch (err) {
      alert(`批量操作失败: ${err.message}`);
    }
  }

  function scheduleReanalyze(preserveManual = true) {
    if (!state.project) return;
    clearTimeout(state.reanalyzeTimer);
    state.reanalyzeTimer = setTimeout(async () => {
      const payload = {
        enable_silence_cut: els.enableSilenceCheck.checked,
        silence_threshold_sec: Number(els.silenceSlider.value),
        enable_filler_cut: els.enableFillerCheck.checked,
        custom_fillers: parseCustomFillers(),
        enable_repeat_cut: els.enableRepeatCheck.checked,
        repeat_similarity: Number(els.repeatSlider.value),
        repeat_window: 3,
        repeat_max_gap_sec: 15.0,
      };
      const res = await fetch(
        `/api/projects/${state.project.project_id}/reanalyze?preserve_manual=${preserveManual}`,
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        }
      );
      if (res.ok) {
        state.project = await res.json();
        renderAll();
      }
    }, 120);
  }

  function switchPlayerMode(mode) {
    if (!state.project) return;
    state.viewMode = mode;
    if (mode === "exported" && state.exportedInfo) {
      els.viewOriginalBtn.classList.remove("active");
      els.viewExportedBtn.classList.add("active");
      els.videoPlayer.src = state.exportedInfo.files.mp4;
    } else {
      els.viewOriginalBtn.classList.add("active");
      els.viewExportedBtn.classList.remove("active");
      els.videoPlayer.src = `/api/projects/${state.project.project_id}/media`;
    }
    renderTimeline();
    updateLiveSubtitleOverlay(0);
  }

  async function exportProject() {
    if (!state.project) return;
    els.exportBtn.disabled = true;
    setLoading(true, "正在调用 FFmpeg filter_complex 渲染录音棚级粗剪成片与多格式工程...");
    try {
      const payload = {
        use_nvenc: els.nvencCheck.checked,
        burn_subtitles: els.burnSubCheck.checked,
        pad_sec: 0.06,
        merge_gap_sec: 0.2,
        crf: 20,
        audio_fade_ms: els.audioFadeCheck.checked ? 12 : 0,
        normalize_audio: els.normalizeAudioCheck.checked,
        subtitle_style: els.subtitleStyleSelect.value,
        strip_trailing_punct: els.stripPunctCheck.checked,
      };
      const res = await fetch(`/api/projects/${state.project.project_id}/export`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      if (!res.ok) {
        const err = await res.json().catch(() => ({}));
        throw new Error(err.detail || `HTTP ${res.status}`);
      }
      const data = await res.json();
      state.exportedInfo = data;
      els.viewExportedBtn.disabled = false;
      renderExportResult(data);
    } catch (err) {
      alert(`导出失败: ${err.message}`);
    } finally {
      els.exportBtn.disabled = false;
      setLoading(false);
    }
  }

  async function openBenchmarkModal() {
    els.benchmarkModal.classList.remove("hidden");
    els.benchmarkBody.innerHTML = "<p>正在加载实测基准对比数据...</p>";
    try {
      const res = await fetch("/api/benchmark");
      const data = await res.json();
      if (!data.ready) {
        els.benchmarkBody.innerHTML = "<p>尚未运行全链路对比基准脚本（outputs/benchmark/benchmark_report.json 未生成）。</p>";
        return;
      }
      const rep = data.report;
      const rows = (rep.datasets || [])
        .map((ds) => {
          const base = ds.asr_results?.upstream_whisper || {};
          const pro = ds.asr_results?.pro_batched_fp16 || ds.asr_results?.pro_fp16 || {};
          const cutBase = ds.cut_results?.upstream_moviepy || {};
          const cutHw = ds.cut_results?.pro_nvenc || {};
          const hwEnc = cutHw.encoder_used || state.bestHwEncoder;
          return `
            <tr>
              <td>${ds.label} (${ds.duration_sec}s)</td>
              <td>${base.elapsed_sec ?? "--"}s / +${base.delta_vram_mb ?? "--"} MiB</td>
              <td>${pro.elapsed_sec ?? "--"}s / +${pro.delta_vram_mb ?? "--"} MiB (${ds.speedup_asr_batched_x ?? ds.speedup_asr_fp16_x ?? "--"}x)</td>
              <td>${cutBase.elapsed_sec ?? "--"}s (${cutBase.file_size_mb ?? "--"} MB)</td>
              <td>${cutHw.elapsed_sec ?? "--"}s [${hwEnc}] (${ds.speedup_cut_nvenc_x ?? "--"}x, ${cutHw.file_size_mb ?? "--"} MB)</td>
            </tr>
          `;
        })
        .join("");

      const evalInfo = rep.detection_evaluation?.summary;
      const evalHtml = evalInfo
        ? `<p class="status-pill">智能粗剪 Ground-Truth 准确率：Silence F1=${(evalInfo.silence.f1 * 100).toFixed(1)}% · Filler F1=${(evalInfo.filler.f1 * 100).toFixed(1)}% · Repeat F1=${(evalInfo.repeat.f1 * 100).toFixed(1)}% · Macro F1=${(evalInfo.macro_f1 * 100).toFixed(1)}%</p>`
        : "";

      const chartsHtml = (data.charts || [])
        .map((c) => `<img src="${c.url}?t=${Date.now()}" alt="${c.name}" />`)
        .join("");

      els.benchmarkBody.innerHTML = `
        ${evalHtml}
        <table class="bench-table">
          <thead>
            <tr>
              <th>测试集</th>
              <th>原版转录 + 净增显存</th>
              <th>Pro (Batched FP16) 转录 + 显存</th>
              <th>原版 MoviePy 剪辑</th>
              <th>Pro 硬件加速剪辑</th>
            </tr>
          </thead>
          <tbody>${rows}</tbody>
        </table>
        <div class="chart-grid">${chartsHtml}</div>
      `;
    } catch (err) {
      els.benchmarkBody.innerHTML = `<p>读取失败: ${err.message}</p>`;
    }
  }

  // 事件绑定
  els.historySelect.addEventListener("change", () => {
    if (els.historySelect.value) restoreProjectById(els.historySelect.value);
  });

  els.deleteProjectBtn.addEventListener("click", async () => {
    if (!state.project) return;
    const pid = state.project.project_id;
    try {
      const res = await fetch(`/api/projects/${pid}`, { method: "DELETE" });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      state.project = null;
      state.exportedInfo = null;
      state.activeSegId = null;
      state.undoStack = [];
      state.redoStack = [];
      updateUndoButtons();
      els.deleteProjectBtn.disabled = true;
      els.exportBtn.disabled = true;
      els.viewExportedBtn.disabled = true;
      els.exportResult.classList.add("hidden");
      els.emptyOverlay.classList.remove("hidden");
      els.videoPlayer.removeAttribute("src");
      els.videoPlayer.load();
      els.segmentList.innerHTML = '<div class="empty-list">暂无字幕片段</div>';
      renderTimeline();
      await refreshHistoryProjects();
    } catch (err) {
      alert(`删除项目失败: ${err.message}`);
    }
  });

  els.loadSampleBtn.addEventListener("click", () => {
    const sample = els.sampleSelect.value;
    if (!sample) return;
    const fd = new FormData();
    fd.append("sample_path", sample);
    fd.append("compute_type", els.computeSelect.value);
    fd.append("batched", String(els.batchedCheck.checked));
    loadProject(fd);
  });

  els.fileInput.addEventListener("change", () => {
    const f = els.fileInput.files?.[0];
    els.fileLabel.textContent = f ? f.name : "选择本地视频/音频";
  });

  els.uploadBtn.addEventListener("click", () => {
    const f = els.fileInput.files?.[0];
    if (!f) {
      alert("请先选择本地视频或音频文件");
      return;
    }
    const fd = new FormData();
    fd.append("file", f);
    fd.append("compute_type", els.computeSelect.value);
    fd.append("batched", String(els.batchedCheck.checked));
    loadProject(fd);
  });

  els.silenceSlider.addEventListener("input", () => {
    els.silenceVal.textContent = `${Number(els.silenceSlider.value).toFixed(1)}s`;
    scheduleReanalyze(true);
  });
  els.repeatSlider.addEventListener("input", () => {
    els.repeatVal.textContent = `${Math.round(Number(els.repeatSlider.value) * 100)}%`;
    scheduleReanalyze(true);
  });
  els.customFillersInput.addEventListener("input", () => scheduleReanalyze(true));
  [els.enableSilenceCheck, els.enableFillerCheck, els.enableRepeatCheck].forEach((el) =>
    el.addEventListener("change", () => scheduleReanalyze(true))
  );

  els.resetRulesBtn.addEventListener("click", () => {
    syncControlsFromConfig({
      enable_silence_cut: true,
      silence_threshold_sec: 0.8,
      enable_filler_cut: true,
      custom_fillers: [],
      enable_repeat_cut: true,
      repeat_similarity: 0.65,
    });
    scheduleReanalyze(false);
  });

  els.undoBtn.addEventListener("click", undo);
  els.redoBtn.addEventListener("click", redo);
  els.keepAllBtn.addEventListener("click", () => batchAction("keep_all"));
  els.applyAutoBtn.addEventListener("click", () => batchAction("apply_auto"));
  els.liveSubCheck.addEventListener("change", () =>
    updateLiveSubtitleOverlay(els.videoPlayer.currentTime || 0)
  );

  els.filterTabs.addEventListener("click", (ev) => {
    const btn = ev.target.closest(".filter-btn");
    if (!btn) return;
    document.querySelectorAll(".filter-btn").forEach((b) => b.classList.remove("active"));
    btn.classList.add("active");
    state.filter = btn.dataset.filter || "all";
    renderSegmentList();
  });

  els.searchInput.addEventListener("input", () => {
    state.search = els.searchInput.value;
    renderSegmentList();
  });

  els.viewOriginalBtn.addEventListener("click", () => switchPlayerMode("original"));
  els.viewExportedBtn.addEventListener("click", () => switchPlayerMode("exported"));
  els.exportBtn.addEventListener("click", exportProject);

  els.openBenchmarkBtn.addEventListener("click", openBenchmarkModal);
  els.closeBenchmarkBtn.addEventListener("click", () => els.benchmarkModal.classList.add("hidden"));

  els.timelineCanvas.addEventListener("click", (ev) => {
    const p = state.project;
    if (!p || !p.video.duration) return;
    const isExported = state.viewMode === "exported" && state.exportedInfo && state.exportedInfo.output_duration_sec > 0;
    const dur = isExported ? Number(state.exportedInfo.output_duration_sec) : p.video.duration;
    const rect = els.timelineCanvas.getBoundingClientRect();
    const ratio = Math.min(1, Math.max(0, (ev.clientX - rect.left) / rect.width));
    els.videoPlayer.currentTime = ratio * dur;
  });

  els.timelineCanvas.addEventListener("mousemove", (ev) => {
    const p = state.project;
    if (!p || !p.video.duration) return;
    const isExported = state.viewMode === "exported" && state.exportedInfo && state.exportedInfo.output_duration_sec > 0;
    const dur = isExported ? Number(state.exportedInfo.output_duration_sec) : p.video.duration;
    const rect = els.timelineCanvas.getBoundingClientRect();
    const ratio = Math.min(1, Math.max(0, (ev.clientX - rect.left) / rect.width));
    const t = ratio * dur;
    if (isExported) {
      const sub = (state.exportedInfo.remapped_subtitles || []).find((s) => t >= s.start && t <= s.end);
      if (!sub) {
        els.timelineTooltip.classList.add("hidden");
        return;
      }
      els.timelineTooltip.style.left = `${ratio * 100}%`;
      els.timelineTooltip.textContent = `成片 #${sub.index} [${fmtSec(sub.start)}] ${String(sub.text).slice(0, 26)}`;
      els.timelineTooltip.classList.remove("hidden");
      return;
    }
    const seg = p.segments.find((s) => t >= s.start && t <= s.end);
    if (!seg) {
      els.timelineTooltip.classList.add("hidden");
      return;
    }
    els.timelineTooltip.style.left = `${ratio * 100}%`;
    els.timelineTooltip.textContent = `#${seg.id} [${fmtSec(seg.start)}] ${seg.text.slice(0, 26)}`;
    els.timelineTooltip.classList.remove("hidden");
  });

  els.timelineCanvas.addEventListener("mouseleave", () => {
    els.timelineTooltip.classList.add("hidden");
  });

  els.videoPlayer.addEventListener("timeupdate", () => {
    const p = state.project;
    if (!p) return;
    renderTimeline();
    updateLiveSubtitleOverlay(els.videoPlayer.currentTime || 0);

    if (state.viewMode !== "original") return;
    const cur = els.videoPlayer.currentTime;
    const seg = p.segments.find((s) => cur >= s.start && cur < s.end);
    if (!seg) return;

    if (els.skipDeletedCheck.checked && !seg.keep && !els.videoPlayer.paused) {
      const nextKeep = p.segments.find((s) => s.start >= seg.end - 0.01 && s.keep);
      if (nextKeep) {
        els.videoPlayer.currentTime = nextKeep.start + 0.01;
      } else {
        els.videoPlayer.pause();
      }
      return;
    }

    if (state.activeSegId !== seg.id) {
      state.activeSegId = seg.id;
      document.querySelectorAll(".seg-item.active").forEach((el) => el.classList.remove("active"));
      const target = document.querySelector(`.seg-item[data-seg-id="${seg.id}"]`);
      if (target) {
        target.classList.add("active");
        target.scrollIntoView({ block: "nearest", behavior: "smooth" });
      }
    }
  });

  // 键盘快捷键（输入框聚焦时自动跳过）
  document.addEventListener("keydown", (ev) => {
    if (!state.project) return;
    const tag = (ev.target?.tagName || "").toUpperCase();
    if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") return;

    if ((ev.ctrlKey || ev.metaKey) && ev.key.toLowerCase() === "z") {
      ev.preventDefault();
      if (ev.shiftKey) redo();
      else undo();
      return;
    }
    if ((ev.ctrlKey || ev.metaKey) && ev.key.toLowerCase() === "y") {
      ev.preventDefault();
      redo();
      return;
    }
    if (ev.code === "Space") {
      ev.preventDefault();
      if (els.videoPlayer.paused) els.videoPlayer.play().catch(() => {});
      else els.videoPlayer.pause();
      return;
    }
    const list = getFilteredSegments();
    if (!list.length) return;
    if (ev.key === "ArrowDown" || ev.key === "ArrowUp") {
      ev.preventDefault();
      const idx = list.findIndex((s) => s.id === state.activeSegId);
      const nextIdx =
        idx < 0
          ? 0
          : ev.key === "ArrowDown"
            ? Math.min(list.length - 1, idx + 1)
            : Math.max(0, idx - 1);
      const targetSeg = list[nextIdx];
      highlightActiveSegment(targetSeg.id, true);
      if (state.viewMode !== "original") switchPlayerMode("original");
      els.videoPlayer.currentTime = targetSeg.start + 0.01;
      return;
    }
    if (ev.key.toLowerCase() === "x" && state.activeSegId !== null) {
      ev.preventDefault();
      const targetSeg = state.project.segments.find((s) => s.id === state.activeSegId);
      if (targetSeg) {
        patchSegments([{ id: targetSeg.id, keep: !targetSeg.keep }]);
      }
    }
  });

  window.addEventListener("resize", renderTimeline);
  initHealthAndSamples();
})();
