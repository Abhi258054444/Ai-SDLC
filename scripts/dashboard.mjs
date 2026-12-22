#!/usr/bin/env node
// Local live dashboard for Ai-SDLC (single project, zero external dependencies).
// Reads <project>/.ai-sdlc/runs/*/events.jsonl and serves artifacts strictly inside <project>/.ai-sdlc/.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { execSync, spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.htm': 'text/html; charset=utf-8',
  '.md': 'text/plain; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
  '.log': 'text/plain; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.jsonl': 'text/plain; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.mp4': 'video/mp4',
  '.webm': 'video/webm',
};

function parseArgs(argv) {
  const flags = {};
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    if (token.startsWith('--')) {
      const key = token.slice(2);
      const next = argv[i + 1];
      if (next !== undefined && !next.startsWith('--')) {
        flags[key] = next;
        i += 1;
      } else {
        flags[key] = true;
      }
    }
  }
  return flags;
}

function resolveProjectDir(flagValue) {
  if (flagValue && typeof flagValue === 'string') return path.resolve(flagValue);
  try {
    return execSync('git rev-parse --show-toplevel', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch {
    return process.cwd();
  }
}

function safeReadJson(filePath) {
  try {
    return JSON.parse(fs.readFileSync(filePath, 'utf8'));
  } catch {
    return null;
  }
}

function parseEvents(filePath) {
  if (!fs.existsSync(filePath)) return [];
  const raw = fs.readFileSync(filePath, 'utf8');
  const events = [];
  for (const line of raw.split(/\r?\n/)) {
    if (!line.trim()) continue;
    try {
      const ev = JSON.parse(line);
      if (ev && typeof ev === 'object') events.push(ev);
    } catch {
      // Skip corrupt line gracefully.
    }
  }
  return events;
}

function expandTemplate(text, vars) {
  if (typeof text !== 'string') return text;
  return text.replace(/\{([a-zA-Z0-9_]+)\}/g, (match, key) => (vars[key] !== undefined ? String(vars[key]) : match));
}

function listFilesRecursive(dir, baseDir, maxDepth = 4, depth = 0) {
  if (depth > maxDepth || !fs.existsSync(dir)) return [];
  const results = [];
  let entries = [];
  try {
    entries = fs.readdirSync(dir, { withFileTypes: true });
  } catch {
    return [];
  }
  for (const entry of entries) {
    if (entry.name.startsWith('.')) continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...listFilesRecursive(full, baseDir, maxDepth, depth + 1));
    } else if (entry.isFile()) {
      const stat = fs.statSync(full);
      results.push({
        path: path.relative(baseDir, full).replace(/\\/g, '/'),
        name: entry.name,
        size: stat.size,
        mtime: stat.mtime.toISOString(),
      });
    }
  }
  return results;
}

function classifyArtifact(relPath) {
  const lower = relPath.toLowerCase();
  if (lower.endsWith('qa-report.html')) return 'qa-report';
  if (lower.includes('/specs/')) return 'design';
  if (lower.includes('/plans/')) return 'plan';
  if (lower.includes('handoff')) return 'handoff';
  if (lower.includes('/qa/')) return 'qa';
  return 'other';
}

function buildRunSummary(projectDir, aiDir, runDirName) {
  const eventsPath = path.join(aiDir, 'runs', runDirName, 'events.jsonl');
  const events = parseEvents(eventsPath);
  if (events.length === 0) return null;

  let workflowName = 'unknown';
  let workflowPath = null;
  let vars = { run: runDirName, feature: runDirName };
  let worktreePath = null;
  let branch = null;
  let baseBranch = null;
  let startedAt = events[0].ts || null;
  let lastEventAt = events[events.length - 1].ts || startedAt;

  const stepMap = new Map();
  const orderFromEvents = [];

  for (const ev of events) {
    const tsMs = Date.parse(ev.ts || '') || null;
    if (ev.type === 'run.started') {
      workflowName = ev.workflowName || workflowName;
      workflowPath = ev.workflowPath || null;
      vars = ev.vars || vars;
      worktreePath = ev.worktreePath || null;
      branch = ev.branch || null;
      baseBranch = ev.baseBranch || null;
      startedAt = ev.ts || startedAt;
    } else if (ev.type === 'worktree.removed') {
      worktreePath = null;
    } else if (ev.type === 'step.started') {
      if (!stepMap.has(ev.stepId)) {
        stepMap.set(ev.stepId, {
          id: ev.stepId,
          title: ev.stepId,
          type: 'step',
          status: 'running',
          round: ev.round || 1,
          maxRounds: 1,
          durationMs: 0,
          activeSince: ev.ts || null,
          rejections: 0,
          summary: '',
          requireFiles: [],
          lastError: null,
        });
        orderFromEvents.push(ev.stepId);
      }
      const s = stepMap.get(ev.stepId);
      s.status = 'running';
      s.round = ev.round || s.round || 1;
      s.activeSince = ev.ts || null;
      s._startMs = tsMs;
    } else if (ev.type === 'step.rejected') {
      const s = stepMap.get(ev.stepId);
      if (s) {
        s.rejections += 1;
        s.lastError = ev.reason || 'Rejected';
      }
    } else if (ev.type === 'step.completed' || ev.type === 'step.failed') {
      if (!stepMap.has(ev.stepId)) {
        stepMap.set(ev.stepId, {
          id: ev.stepId,
          title: ev.stepId,
          type: 'step',
          status: ev.type === 'step.completed' ? 'done' : 'failed',
          round: ev.round || 1,
          maxRounds: 1,
          durationMs: 0,
          activeSince: null,
          rejections: 0,
          summary: '',
          requireFiles: [],
          lastError: null,
        });
        orderFromEvents.push(ev.stepId);
      }
      const s = stepMap.get(ev.stepId);
      if (s._startMs && tsMs && tsMs >= s._startMs) {
        s.durationMs += tsMs - s._startMs;
      }
      s._startMs = null;
      s.activeSince = null;
      s.round = ev.round || s.round || 1;
      s.status = ev.type === 'step.completed' ? 'done' : 'failed';
      s.summary = ev.summary || '';
      if (ev.type === 'step.completed') s.lastError = null;
    }
  }

  const wf = workflowPath ? safeReadJson(workflowPath) : null;
  const steps = [];
  if (wf && Array.isArray(wf.steps)) {
    for (const def of wf.steps) {
      const existing = stepMap.get(def.id);
      const reqFiles = (def.requireFiles || []).map((f) => expandTemplate(f, vars));
      if (existing) {
        steps.push({
          id: def.id,
          title: def.title || def.id,
          type: def.type === 'compact' ? 'compact' : 'step',
          status: existing.status,
          round: existing.round,
          maxRounds: def.maxRounds || 1,
          durationMs: existing.durationMs,
          activeSince: existing.activeSince,
          rejections: existing.rejections,
          summary: existing.summary,
          lastError: existing.lastError,
          requireFiles: reqFiles,
        });
      } else {
        steps.push({
          id: def.id,
          title: def.title || def.id,
          type: def.type === 'compact' ? 'compact' : 'step',
          status: 'pending',
          round: 0,
          maxRounds: def.maxRounds || 1,
          durationMs: 0,
          activeSince: null,
          rejections: 0,
          summary: '',
          lastError: null,
          requireFiles: reqFiles,
        });
      }
    }
  } else {
    for (const id of orderFromEvents) {
      const s = stepMap.get(id);
      steps.push({
        id: s.id,
        title: s.title,
        type: s.type,
        status: s.status,
        round: s.round,
        maxRounds: s.maxRounds,
        durationMs: s.durationMs,
        activeSince: s.activeSince,
        rejections: s.rejections,
        summary: s.summary,
        lastError: s.lastError,
        requireFiles: s.requireFiles,
      });
    }
  }

  const activeStep = steps.find((s) => s.status === 'running') || null;
  const failedBlocked = steps.find((s) => s.status === 'failed' && s.round >= s.maxRounds) || null;
  const allDone = steps.length > 0 && steps.every((s) => s.status === 'done');
  const overallStatus = activeStep
    ? 'running'
    : failedBlocked
      ? 'blocked'
      : allDone
        ? 'done'
        : 'idle';

  const completedCount = steps.filter((s) => s.status === 'done').length;
  const totalDurationMs = steps.reduce((acc, s) => acc + (s.durationMs || 0), 0);

  // Discover artifacts strictly under .ai-sdlc/ matching this run/feature.
  const allAiFiles = listFilesRecursive(aiDir, aiDir, 4);
  const feature = String(vars.feature || runDirName);
  const runPrefix = `runs/${runDirName}/`;
  const qaPrefix = `qa/${feature}/`;
  const specName = `${feature}-design.md`;
  const planName = `${feature}.md`;

  const artifacts = allAiFiles
    .filter((f) => {
      if (f.path.startsWith(runPrefix)) return true;
      if (f.path.startsWith(qaPrefix)) return true;
      if (f.path === `specs/${specName}`) return true;
      if (f.path === `plans/${planName}`) return true;
      return false;
    })
    .map((f) => ({ ...f, category: classifyArtifact(f.path) }));

  return {
    run: runDirName,
    feature,
    workflow: workflowName,
    status: overallStatus,
    activeStep: activeStep ? { id: activeStep.id, title: activeStep.title, round: activeStep.round, maxRounds: activeStep.maxRounds, activeSince: activeStep.activeSince } : null,
    completedCount,
    totalSteps: steps.length,
    totalDurationMs,
    startedAt,
    lastEventAt,
    branch,
    baseBranch,
    worktreePath,
    steps,
    artifacts,
  };
}

function collectDashboardData(projectDir) {
  const aiDir = path.join(projectDir, '.ai-sdlc');
  const runsDir = path.join(aiDir, 'runs');
  const runs = [];
  if (fs.existsSync(runsDir)) {
    for (const entry of fs.readdirSync(runsDir, { withFileTypes: true })) {
      if (!entry.isDirectory()) continue;
      const summary = buildRunSummary(projectDir, aiDir, entry.name);
      if (summary) runs.push(summary);
    }
  }
  runs.sort((a, b) => Date.parse(b.lastEventAt || 0) - Date.parse(a.lastEventAt || 0));

  const sharedArtifacts = listFilesRecursive(aiDir, aiDir, 3)
    .filter((f) => !f.path.startsWith('worktrees/'))
    .map((f) => ({ ...f, category: classifyArtifact(f.path) }));

  return {
    projectName: path.basename(projectDir),
    projectDir,
    generatedAt: new Date().toISOString(),
    runs,
    sharedArtifacts,
  };
}

function renderDashboardHtml() {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Ai-SDLC Dashboard</title>
<style>
  :root {
    --bg: #0f1115; --panel: #161922; --panel-2: #1d212d; --border: #2a3040;
    --text: #e6e9f2; --muted: #8f98ad; --accent: #6ea8fe;
    --ok: #3ddc97; --warn: #f4b942; --bad: #ff6b6b; --compact: #b48eff;
  }
  * { box-sizing: border-box; }
  body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: var(--bg); color: var(--text); height: 100vh; display: flex; flex-direction: column; }
  header { display: flex; align-items: center; justify-content: space-between; padding: 12px 20px; background: var(--panel); border-bottom: 1px solid var(--border); }
  header h1 { margin: 0; font-size: 16px; font-weight: 600; display: flex; gap: 10px; align-items: center; }
  .pill { font-size: 11px; padding: 3px 8px; border-radius: 999px; border: 1px solid var(--border); color: var(--muted); font-weight: 600; letter-spacing: 0.02em; }
  .pill.live { color: var(--ok); border-color: rgba(61,220,151,0.35); background: rgba(61,220,151,0.08); }
  .pill.running { color: var(--accent); border-color: rgba(110,168,254,0.4); background: rgba(110,168,254,0.1); }
  .pill.done { color: var(--ok); border-color: rgba(61,220,151,0.4); background: rgba(61,220,151,0.1); }
  .pill.blocked { color: var(--bad); border-color: rgba(255,107,107,0.4); background: rgba(255,107,107,0.1); }
  .pill.compact { color: var(--compact); border-color: rgba(180,142,255,0.4); background: rgba(180,142,255,0.1); }
  main { flex: 1; display: grid; grid-template-columns: 280px 1fr; min-height: 0; }
  aside { background: var(--panel); border-right: 1px solid var(--border); overflow-y: auto; padding: 12px; }
  .section-label { font-size: 11px; color: var(--muted); text-transform: uppercase; letter-spacing: 0.08em; margin: 4px 8px 8px; }
  .run-item { padding: 10px 12px; border-radius: 8px; cursor: pointer; margin-bottom: 6px; border: 1px solid transparent; transition: background 0.15s; }
  .run-item:hover { background: var(--panel-2); }
  .run-item.active { background: var(--panel-2); border-color: var(--accent); }
  .run-title { font-size: 14px; font-weight: 600; display: flex; justify-content: space-between; align-items: center; gap: 6px; }
  .run-meta { font-size: 12px; color: var(--muted); margin-top: 4px; display: flex; justify-content: space-between; }
  .content { overflow-y: auto; padding: 20px 24px; }
  .empty { padding: 48px 24px; text-align: center; color: var(--muted); }
  .empty code { display: inline-block; margin-top: 12px; background: var(--panel); border: 1px solid var(--border); padding: 10px 14px; border-radius: 8px; color: var(--text); }
  .run-header { display: flex; justify-content: space-between; align-items: flex-start; gap: 16px; margin-bottom: 18px; }
  .run-header h2 { margin: 0 0 6px; font-size: 20px; }
  .sub { font-size: 13px; color: var(--muted); display: flex; flex-wrap: wrap; gap: 12px; }
  .cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 12px; margin-bottom: 20px; }
  .card { background: var(--panel); border: 1px solid var(--border); border-radius: 10px; padding: 12px 14px; }
  .card .k { font-size: 11px; color: var(--muted); text-transform: uppercase; letter-spacing: 0.06em; }
  .card .v { font-size: 18px; font-weight: 600; margin-top: 4px; }
  .panel { background: var(--panel); border: 1px solid var(--border); border-radius: 10px; margin-bottom: 18px; overflow: hidden; }
  .panel-head { padding: 12px 16px; border-bottom: 1px solid var(--border); font-size: 13px; font-weight: 600; display: flex; justify-content: space-between; align-items: center; }
  table { width: 100%; border-collapse: collapse; font-size: 13px; }
  th, td { text-align: left; padding: 10px 16px; border-bottom: 1px solid rgba(42,48,64,0.6); vertical-align: top; }
  th { font-size: 11px; color: var(--muted); text-transform: uppercase; letter-spacing: 0.05em; }
  tr:last-child td { border-bottom: none; }
  .status-dot { display: inline-block; width: 8px; height: 8px; border-radius: 50%; margin-right: 8px; }
  .dot-done { background: var(--ok); } .dot-running { background: var(--accent); box-shadow: 0 0 0 3px rgba(110,168,254,0.2); }
  .dot-failed, .dot-blocked { background: var(--bad); } .dot-pending, .dot-idle { background: #566078; }
  .bar-wrap { width: 100px; height: 6px; background: var(--panel-2); border-radius: 99px; overflow: hidden; margin-top: 6px; }
  .bar { height: 100%; background: var(--accent); }
  .bar.done { background: var(--ok); } .bar.failed { background: var(--bad); }
  .art-grid { display: grid; grid-template-columns: 260px 1fr; min-height: 280px; }
  .art-list { border-right: 1px solid var(--border); max-height: 460px; overflow-y: auto; padding: 8px; }
  .art-btn { width: 100%; text-align: left; background: transparent; border: 1px solid transparent; color: var(--text); padding: 8px 10px; border-radius: 6px; cursor: pointer; font-size: 12px; display: flex; justify-content: space-between; gap: 8px; }
  .art-btn:hover { background: var(--panel-2); }
  .art-btn.active { background: var(--panel-2); border-color: var(--accent); }
  .art-view { padding: 14px 16px; max-height: 460px; overflow: auto; }
  .art-view pre { margin: 0; white-space: pre-wrap; word-break: break-word; font-size: 12.5px; line-height: 1.5; font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
  .art-view img { max-width: 100%; border-radius: 6px; border: 1px solid var(--border); }
  .art-view iframe { width: 100%; height: 420px; border: 1px solid var(--border); border-radius: 6px; background: #fff; }
  .md h1,.md h2,.md h3 { margin: 12px 0 6px; } .md p { margin: 6px 0; line-height: 1.55; font-size: 13px; }
  .md code { background: var(--panel-2); padding: 1px 5px; border-radius: 4px; font-size: 12px; }
  .md pre { background: var(--panel-2); padding: 10px; border-radius: 6px; overflow-x: auto; margin: 8px 0; }
  .md ul { margin: 6px 0 6px 18px; padding: 0; font-size: 13px; line-height: 1.5; }
  .muted { color: var(--muted); }
  .err { color: var(--bad); font-size: 12px; margin-top: 4px; }
</style>
</head>
<body>
<header>
  <h1>Ai-SDLC Dashboard <span id="projName" class="pill">loading…</span></h1>
  <div style="display:flex;gap:8px;align-items:center;">
    <span id="liveBadge" class="pill live">● Live (3s)</span>
  </div>
</header>
<main>
  <aside>
    <div class="section-label">Tasks / Runs</div>
    <div id="runList"></div>
  </aside>
  <section class="content" id="content">
    <div class="empty">Loading project runs…</div>
  </section>
</main>
<script>
  let state = null;
  let selectedRun = null;
  let selectedArtifact = null;

  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  }

  function fmtDur(ms) {
    if (!ms || ms < 0) return '0s';
    const sec = Math.floor(ms / 1000);
    const h = Math.floor(sec / 3600);
    const m = Math.floor((sec % 3600) / 60);
    const s = sec % 60;
    if (h > 0) return h + 'h ' + m + 'm';
    if (m > 0) return m + 'm ' + s + 's';
    return s + 's';
  }

  function stepElapsed(s) {
    let ms = s.durationMs || 0;
    if (s.status === 'running' && s.activeSince) {
      const start = Date.parse(s.activeSince);
      if (start) ms += Math.max(0, Date.now() - start);
    }
    return ms;
  }

  function renderMd(md) {
    const lines = md.split(/\\r?\\n/);
    let html = '';
    let inCode = false;
    let inList = false;
    for (const raw of lines) {
      if (raw.startsWith('\`\`\`')) {
        if (inList) { html += '</ul>'; inList = false; }
        html += inCode ? '</pre>' : '<pre>';
        inCode = !inCode;
        continue;
      }
      if (inCode) { html += esc(raw) + '\\n'; continue; }
      const line = esc(raw).replace(/\`([^\`]+)\`/g, '<code>$1</code>').replace(/\\*\\*([^*]+)\\*\\*/g, '<strong>$1</strong>');
      if (/^###\\s+/.test(raw)) { if (inList) { html += '</ul>'; inList = false; } html += '<h3>' + line.replace(/^###\\s+/, '') + '</h3>'; }
      else if (/^##\\s+/.test(raw)) { if (inList) { html += '</ul>'; inList = false; } html += '<h2>' + line.replace(/^##\\s+/, '') + '</h2>'; }
      else if (/^#\\s+/.test(raw)) { if (inList) { html += '</ul>'; inList = false; } html += '<h1>' + line.replace(/^#\\s+/, '') + '</h1>'; }
      else if (/^[-*]\\s+/.test(raw)) { if (!inList) { html += '<ul>'; inList = true; } html += '<li>' + line.replace(/^[-*]\\s+/, '') + '</li>'; }
      else if (!raw.trim()) { if (inList) { html += '</ul>'; inList = false; } }
      else { if (inList) { html += '</ul>'; inList = false; } html += '<p>' + line + '</p>'; }
    }
    if (inList) html += '</ul>';
    if (inCode) html += '</pre>';
    return '<div class="md">' + html + '</div>';
  }

  async function openArtifact(relPath) {
    selectedArtifact = relPath;
    document.querySelectorAll('.art-btn').forEach(b => b.classList.toggle('active', b.dataset.path === relPath));
    const view = document.getElementById('artView');
    if (!view) return;
    const lower = relPath.toLowerCase();
    const url = '/api/artifact?path=' + encodeURIComponent(relPath);
    if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp') || lower.endsWith('.gif')) {
      view.innerHTML = '<img src="' + url + '" alt="' + esc(relPath) + '" />';
    } else if (lower.endsWith('.mp4') || lower.endsWith('.webm')) {
      view.innerHTML = '<video controls style="max-width:100%" src="' + url + '"></video>';
    } else if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      view.innerHTML = '<div style="margin-bottom:8px;font-size:12px;"><a style="color:var(--accent)" href="' + url + '" target="_blank">Open in new tab ↗</a></div><iframe src="' + url + '"></iframe>';
    } else {
      view.innerHTML = '<div class="muted">Loading…</div>';
      const res = await fetch(url);
      if (!res.ok) { view.innerHTML = '<div class="err">Could not load artifact.</div>'; return; }
      const text = await res.text();
      if (lower.endsWith('.md')) view.innerHTML = renderMd(text);
      else view.innerHTML = '<pre>' + esc(text) + '</pre>';
    }
  }

  function render() {
    if (!state) return;
    document.getElementById('projName').textContent = state.projectName;
    const runList = document.getElementById('runList');
    const content = document.getElementById('content');

    if (state.runs.length === 0) {
      runList.innerHTML = '<div class="muted" style="padding:8px;font-size:12px;">No runs yet</div>';
      content.innerHTML = '<div class="empty"><h2>No workflow runs found yet</h2><p>Start a run in this project and it will appear here automatically:</p><code>node &lt;plugin&gt;/scripts/workflow.mjs init full-feature --name my-feature</code></div>';
      return;
    }

    if (!selectedRun || !state.runs.some(r => r.run === selectedRun)) {
      selectedRun = state.runs[0].run;
    }

    runList.innerHTML = state.runs.map(r => {
      const total = r.steps.reduce((a, s) => a + stepElapsed(s), 0);
      const sub = r.activeStep ? r.activeStep.id + (r.activeStep.maxRounds > 1 ? ' (R' + r.activeStep.round + ')' : '') : r.status;
      return '<div class="run-item ' + (r.run === selectedRun ? 'active' : '') + '" onclick="selectRun(\\'' + esc(r.run) + '\\')">' +
        '<div class="run-title"><span><span class="status-dot dot-' + esc(r.status) + '"></span>' + esc(r.run) + '</span><span class="pill ' + esc(r.status) + '">' + esc(r.status) + '</span></div>' +
        '<div class="run-meta"><span>' + esc(sub) + '</span><span>' + fmtDur(total) + '</span></div></div>';
    }).join('');

    const run = state.runs.find(r => r.run === selectedRun);
    const totalMs = run.steps.reduce((a, s) => a + stepElapsed(s), 0);
    const maxStepMs = Math.max(1000, ...run.steps.map(stepElapsed));
    const artifacts = run.artifacts.length > 0 ? run.artifacts : state.sharedArtifacts;
    if (!selectedArtifact || !artifacts.some(a => a.path === selectedArtifact)) {
      selectedArtifact = artifacts[0] ? artifacts[0].path : null;
    }

    const rows = run.steps.map(s => {
      const el = stepElapsed(s);
      const pct = Math.min(100, Math.round((el / maxStepMs) * 100));
      const badge = s.type === 'compact' ? ' <span class="pill compact">compact</span>' : '';
      const round = s.maxRounds > 1 ? ' <span class="muted">(R' + (s.round || 0) + '/' + s.maxRounds + ')</span>' : '';
      const summary = s.summary ? '<div class="muted" style="font-size:12px;margin-top:2px;">' + esc(s.summary) + '</div>' : '';
      const err = s.lastError ? '<div class="err">' + esc(s.lastError) + '</div>' : '';
      return '<tr>' +
        '<td><span class="status-dot dot-' + esc(s.status) + '"></span><strong>' + esc(s.id) + '</strong>' + badge + round + '<div class="muted" style="font-size:12px;">' + esc(s.title) + '</div>' + summary + err + '</td>' +
        '<td><span class="pill ' + esc(s.status) + '">' + esc(s.status) + '</span></td>' +
        '<td data-step-timer="' + esc(s.id) + '">' + (el > 0 || s.status === 'running' ? fmtDur(el) : '—') + '<div class="bar-wrap"><div class="bar ' + esc(s.status) + '" style="width:' + pct + '%"></div></div></td>' +
      '</tr>';
    }).join('');

    const artButtons = artifacts.map(a =>
      '<button class="art-btn ' + (a.path === selectedArtifact ? 'active' : '') + '" data-path="' + esc(a.path) + '" onclick="openArtifact(\\'' + esc(a.path) + '\\')">' +
      '<span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">' + esc(a.name) + '</span><span class="pill">' + esc(a.category) + '</span></button>'
    ).join('') || '<div class="muted" style="padding:12px;font-size:12px;">No artifacts yet</div>';

    content.innerHTML =
      '<div class="run-header"><div><h2>' + esc(run.run) + '</h2><div class="sub">' +
      '<span>Workflow: <strong>' + esc(run.workflow) + '</strong></span>' +
      (run.branch ? '<span>Branch: <strong>' + esc(run.branch) + '</strong></span>' : '') +
      (run.worktreePath ? '<span>Worktree: isolated</span>' : '') +
      '</div></div><span class="pill ' + esc(run.status) + '">' + esc(run.status.toUpperCase()) + '</span></div>' +
      '<div class="cards">' +
        '<div class="card"><div class="k">Current Stage</div><div class="v">' + esc(run.activeStep ? run.activeStep.id : (run.status === 'done' ? 'Finished' : run.status)) + '</div></div>' +
        '<div class="card"><div class="k">Progress</div><div class="v">' + run.completedCount + ' / ' + run.totalSteps + '</div></div>' +
        '<div class="card"><div class="k">Total Time</div><div class="v" id="totalTimer">' + fmtDur(totalMs) + '</div></div>' +
        '<div class="card"><div class="k">Artifacts</div><div class="v">' + artifacts.length + '</div></div>' +
      '</div>' +
      '<div class="panel"><div class="panel-head"><span>Stages & Timing</span><span class="muted">Live elapsed time</span></div>' +
      '<table><thead><tr><th>Stage</th><th>Status</th><th>Time</th></tr></thead><tbody>' + rows + '</tbody></table></div>' +
      '<div class="panel"><div class="panel-head"><span>Artifacts (.ai-sdlc/)</span><span class="muted">' + esc(selectedArtifact || '') + '</span></div>' +
      '<div class="art-grid"><div class="art-list">' + artButtons + '</div><div class="art-view" id="artView"><div class="muted">Select an artifact to preview.</div></div></div></div>';

    if (selectedArtifact) openArtifact(selectedArtifact);
  }

  function selectRun(name) {
    selectedRun = name;
    selectedArtifact = null;
    render();
  }

  async function refresh() {
    try {
      const res = await fetch('/api/runs');
      if (!res.ok) return;
      state = await res.json();
      render();
    } catch {}
  }

  // Smooth 1-second timer tick for running stage without reloading DOM.
  setInterval(() => {
    if (!state || !selectedRun) return;
    const run = state.runs.find(r => r.run === selectedRun);
    if (!run || run.status !== 'running') return;
    const totalMs = run.steps.reduce((a, s) => a + stepElapsed(s), 0);
    const totalEl = document.getElementById('totalTimer');
    if (totalEl) totalEl.textContent = fmtDur(totalMs);
    for (const s of run.steps) {
      if (s.status !== 'running') continue;
      const cell = document.querySelector('[data-step-timer="' + s.id + '"]');
      if (cell && cell.firstChild) cell.firstChild.nodeValue = fmtDur(stepElapsed(s));
    }
  }, 1000);

  refresh();
  setInterval(refresh, 3000);
</script>
</body>
</html>`;
}

function openBrowser(url) {
  const cmd = process.platform === 'darwin' ? 'open' : process.platform === 'win32' ? 'start' : 'xdg-open';
  try {
    spawn(cmd, [url], { detached: true, stdio: 'ignore' }).unref();
  } catch {
    // Non-fatal; URL is printed to stdout.
  }
}

function startServer() {
  const flags = parseArgs(process.argv.slice(2));
  const projectDir = resolveProjectDir(flags.project);
  const aiDir = path.resolve(projectDir, '.ai-sdlc');
  const projectCfg = safeReadJson(path.join(aiDir, 'config.json')) || {};
  const defaultPort = Number.isInteger(Number(projectCfg.dashboardPort)) && Number(projectCfg.dashboardPort) > 0
    ? Number(projectCfg.dashboardPort)
    : 4321;
  const port = flags.port !== undefined ? Number(flags.port) : defaultPort;

  if (!Number.isInteger(port) || port < 0 || port > 65535) {
    process.stderr.write(`Invalid --port: ${flags.port}\n`);
    process.exit(1);
  }

  const server = http.createServer((req, res) => {
    const reqUrl = new URL(req.url || '/', 'http://127.0.0.1');

    if (reqUrl.pathname === '/' || reqUrl.pathname === '/index.html') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(renderDashboardHtml());
      return;
    }

    if (reqUrl.pathname === '/api/runs') {
      const data = collectDashboardData(projectDir);
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(data));
      return;
    }

    if (reqUrl.pathname === '/api/artifact') {
      const rel = reqUrl.searchParams.get('path') || '';
      const resolved = path.resolve(aiDir, rel);
      const allowedPrefix = aiDir.endsWith(path.sep) ? aiDir : aiDir + path.sep;
      if (!rel || !resolved.startsWith(allowedPrefix) || !fs.existsSync(resolved) || !fs.statSync(resolved).isFile()) {
        res.writeHead(404, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ error: 'Artifact not found or outside .ai-sdlc/' }));
        return;
      }
      const ext = path.extname(resolved).toLowerCase();
      res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
      fs.createReadStream(resolved).pipe(res);
      return;
    }

    res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
    res.end('Not found');
  });

  server.listen(port, '127.0.0.1', () => {
    const addr = server.address();
    const actualPort = typeof addr === 'object' && addr ? addr.port : port;
    const url = `http://127.0.0.1:${actualPort}`;
    process.stdout.write(`Ai-SDLC dashboard running at ${url} (project: ${projectDir})\n`);
    if (flags.open) openBrowser(url);
  });
}

startServer();
