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
    --bg: #0a0a0c;
    --surface: #111114;
    --surface-hover: #18181d;
    --surface-active: #1d1d24;
    --border: rgba(255, 255, 255, 0.08);
    --border-strong: rgba(255, 255, 255, 0.14);
    --text: #ededf0;
    --text-2: #a0a0ab;
    --text-3: #6e6e7a;
    --accent: #5e9cff;
    --accent-soft: rgba(94, 156, 255, 0.12);
    --ok: #34d399;
    --ok-soft: rgba(52, 211, 153, 0.12);
    --bad: #f87171;
    --bad-soft: rgba(248, 113, 113, 0.12);
    --compact: #a78bfa;
    --compact-soft: rgba(167, 139, 250, 0.12);
    --mono: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
    --sans: -apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", Roboto, sans-serif;
  }
  [data-theme="light"] {
    --bg: #fafafa;
    --surface: #ffffff;
    --surface-hover: #f3f3f5;
    --surface-active: #ececf0;
    --border: rgba(0, 0, 0, 0.08);
    --border-strong: rgba(0, 0, 0, 0.15);
    --text: #141418;
    --text-2: #52525e;
    --text-3: #858594;
    --accent: #2563eb;
    --accent-soft: rgba(37, 99, 235, 0.09);
    --ok: #059669;
    --ok-soft: rgba(5, 150, 105, 0.1);
    --bad: #dc2626;
    --bad-soft: rgba(220, 38, 38, 0.09);
    --compact: #7c3aed;
    --compact-soft: rgba(124, 58, 237, 0.09);
  }
  * { box-sizing: border-box; }
  html, body { height: 100%; }
  body {
    margin: 0;
    font-family: var(--sans);
    background: var(--bg);
    color: var(--text);
    display: flex;
    flex-direction: column;
    -webkit-font-smoothing: antialiased;
    font-size: 13.5px;
    line-height: 1.45;
  }
  header {
    height: 52px;
    flex-shrink: 0;
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 0 20px;
    background: var(--surface);
    border-bottom: 1px solid var(--border);
  }
  .brand {
    display: flex;
    align-items: center;
    gap: 10px;
    font-size: 14px;
    font-weight: 600;
    letter-spacing: -0.01em;
    margin: 0;
  }
  .brand-mark {
    width: 18px;
    height: 18px;
    border-radius: 5px;
    background: var(--text);
    color: var(--bg);
    display: inline-flex;
    align-items: center;
    justify-content: center;
    font-size: 11px;
    font-weight: 700;
  }
  .crumb-sep { color: var(--text-3); font-weight: 400; }
  .proj-name { color: var(--text-2); font-weight: 500; }
  .header-right { display: flex; align-items: center; gap: 12px; }
  .live-ind {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-size: 12px;
    color: var(--text-2);
  }
  .pulse {
    width: 6px;
    height: 6px;
    border-radius: 50%;
    background: var(--ok);
    animation: pulse 2.2s ease-in-out infinite;
  }
  @keyframes pulse {
    0%, 100% { opacity: 1; transform: scale(1); }
    50% { opacity: 0.4; transform: scale(0.85); }
  }
  .icon-btn {
    border: 1px solid var(--border);
    background: transparent;
    color: var(--text-2);
    border-radius: 6px;
    height: 28px;
    padding: 0 9px;
    font-size: 12px;
    cursor: pointer;
    display: inline-flex;
    align-items: center;
    gap: 5px;
    transition: background 0.12s, color 0.12s, border-color 0.12s;
  }
  .icon-btn:hover { background: var(--surface-hover); color: var(--text); border-color: var(--border-strong); }

  main {
    flex: 1;
    display: grid;
    grid-template-columns: 260px 1fr;
    min-height: 0;
  }
  aside {
    background: var(--surface);
    border-right: 1px solid var(--border);
    display: flex;
    flex-direction: column;
    min-height: 0;
  }
  .aside-head {
    padding: 14px 16px 8px;
    font-size: 11px;
    font-weight: 600;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--text-3);
    display: flex;
    justify-content: space-between;
    align-items: center;
  }
  .aside-search {
    margin: 0 12px 8px;
    padding: 6px 10px;
    border-radius: 6px;
    border: 1px solid var(--border);
    background: var(--bg);
    color: var(--text);
    font-size: 12px;
    outline: none;
  }
  .aside-search:focus { border-color: var(--accent); }
  .run-list { flex: 1; overflow-y: auto; padding: 4px 8px 12px; }
  .run-item {
    padding: 9px 10px;
    border-radius: 7px;
    cursor: pointer;
    margin-bottom: 2px;
    transition: background 0.12s;
    position: relative;
  }
  .run-item:hover { background: var(--surface-hover); }
  .run-item.active { background: var(--surface-active); }
  .run-item.active::before {
    content: "";
    position: absolute;
    left: 0;
    top: 8px;
    bottom: 8px;
    width: 2.5px;
    border-radius: 2px;
    background: var(--accent);
  }
  .run-top {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 8px;
    font-size: 13px;
    font-weight: 500;
  }
  .run-name {
    display: flex;
    align-items: center;
    gap: 8px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .run-sub {
    margin-top: 3px;
    padding-left: 16px;
    display: flex;
    justify-content: space-between;
    font-size: 11.5px;
    color: var(--text-3);
    font-variant-numeric: tabular-nums;
  }
  .dot {
    width: 7px;
    height: 7px;
    border-radius: 50%;
    flex-shrink: 0;
    background: var(--text-3);
  }
  .dot.done { background: var(--ok); }
  .dot.running { background: var(--accent); box-shadow: 0 0 0 3px var(--accent-soft); }
  .dot.failed, .dot.blocked { background: var(--bad); }

  .content {
    overflow-y: auto;
    padding: 28px 36px 48px;
    min-width: 0;
  }
  .inner { max-width: 980px; margin: 0 auto; }

  .empty {
    max-width: 480px;
    margin: 90px auto 0;
    text-align: center;
  }
  .empty h2 { margin: 0 0 8px; font-size: 17px; font-weight: 600; letter-spacing: -0.01em; }
  .empty p { margin: 0 0 18px; color: var(--text-2); font-size: 13px; }
  .cmd-box {
    display: inline-flex;
    align-items: center;
    gap: 10px;
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 8px;
    padding: 9px 12px;
    font-family: var(--mono);
    font-size: 12px;
    color: var(--text);
  }

  .run-head {
    display: flex;
    align-items: flex-start;
    justify-content: space-between;
    gap: 16px;
    margin-bottom: 14px;
  }
  .run-head h2 {
    margin: 0;
    font-size: 22px;
    font-weight: 600;
    letter-spacing: -0.02em;
  }
  .meta-row {
    margin-top: 6px;
    display: flex;
    flex-wrap: wrap;
    gap: 8px 14px;
    font-size: 12.5px;
    color: var(--text-2);
  }
  .meta-row code {
    font-family: var(--mono);
    font-size: 11.5px;
    color: var(--text);
    background: var(--surface-hover);
    padding: 1px 6px;
    border-radius: 4px;
  }
  .status-badge {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-size: 11.5px;
    font-weight: 600;
    padding: 4px 10px;
    border-radius: 999px;
    text-transform: capitalize;
    letter-spacing: 0.01em;
    background: var(--surface-hover);
    color: var(--text-2);
    flex-shrink: 0;
  }
  .status-badge.running { background: var(--accent-soft); color: var(--accent); }
  .status-badge.done { background: var(--ok-soft); color: var(--ok); }
  .status-badge.blocked, .status-badge.failed { background: var(--bad-soft); color: var(--bad); }

  .progress-track {
    width: 100%;
    height: 4px;
    background: var(--surface-active);
    border-radius: 999px;
    overflow: hidden;
    margin: 14px 0 12px;
  }
  .progress-fill {
    height: 100%;
    background: var(--accent);
    border-radius: 999px;
    transition: width 0.3s ease;
  }
  .progress-fill.done { background: var(--ok); }
  .progress-fill.blocked { background: var(--bad); }

  .stat-strip {
    display: flex;
    flex-wrap: wrap;
    gap: 24px;
    font-size: 12.5px;
    color: var(--text-2);
    margin-bottom: 22px;
    font-variant-numeric: tabular-nums;
  }
  .stat-strip strong { color: var(--text); font-weight: 600; }

  .tabs {
    display: inline-flex;
    gap: 4px;
    border-bottom: 1px solid var(--border);
    width: 100%;
    margin-bottom: 18px;
  }
  .tab {
    border: none;
    background: transparent;
    color: var(--text-2);
    font-size: 13px;
    font-weight: 500;
    padding: 8px 4px 10px;
    margin-right: 18px;
    cursor: pointer;
    position: relative;
    transition: color 0.12s;
  }
  .tab:hover { color: var(--text); }
  .tab.active { color: var(--text); }
  .tab.active::after {
    content: "";
    position: absolute;
    left: 0;
    right: 0;
    bottom: -1px;
    height: 2px;
    background: var(--text);
    border-radius: 2px;
  }
  .tab-count {
    margin-left: 5px;
    font-size: 11px;
    color: var(--text-3);
    font-variant-numeric: tabular-nums;
  }

  /* Timeline */
  .timeline { display: flex; flex-direction: column; }
  .step {
    display: grid;
    grid-template-columns: 28px 1fr auto;
    gap: 0 12px;
    align-items: start;
    position: relative;
    padding-bottom: 18px;
  }
  .step:last-child { padding-bottom: 4px; }
  .step-rail {
    display: flex;
    flex-direction: column;
    align-items: center;
    height: 100%;
    position: relative;
  }
  .step:not(:last-child) .step-rail::after {
    content: "";
    position: absolute;
    top: 22px;
    bottom: -18px;
    width: 1px;
    background: var(--border);
  }
  .step.done:not(:last-child) .step-rail::after { background: var(--ok-soft); }
  .step-node {
    width: 20px;
    height: 20px;
    border-radius: 50%;
    display: flex;
    align-items: center;
    justify-content: center;
    background: var(--bg);
    border: 1.5px solid var(--border-strong);
    color: var(--text-3);
    z-index: 1;
    margin-top: 1px;
  }
  .step.done .step-node { border-color: var(--ok); background: var(--ok-soft); color: var(--ok); }
  .step.running .step-node { border-color: var(--accent); background: var(--accent-soft); color: var(--accent); box-shadow: 0 0 0 4px var(--accent-soft); }
  .step.failed .step-node { border-color: var(--bad); background: var(--bad-soft); color: var(--bad); }
  .step.pending .step-title { color: var(--text-2); }
  .step-body { min-width: 0; }
  .step-title-row { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
  .step-title { font-size: 13.5px; font-weight: 500; color: var(--text); }
  .step-id { font-family: var(--mono); font-size: 11px; color: var(--text-3); }
  .tag {
    font-size: 10.5px;
    font-weight: 600;
    padding: 1px 6px;
    border-radius: 4px;
    background: var(--surface-hover);
    color: var(--text-2);
  }
  .tag.compact { background: var(--compact-soft); color: var(--compact); }
  .tag.round { background: var(--accent-soft); color: var(--accent); font-variant-numeric: tabular-nums; }
  .step-summary {
    margin-top: 4px;
    font-size: 12.5px;
    color: var(--text-2);
    line-height: 1.5;
  }
  .step-error {
    margin-top: 6px;
    font-size: 12px;
    color: var(--bad);
    background: var(--bad-soft);
    padding: 6px 10px;
    border-radius: 6px;
  }
  .step-time {
    font-family: var(--mono);
    font-size: 12px;
    color: var(--text-3);
    font-variant-numeric: tabular-nums;
    padding-top: 2px;
    white-space: nowrap;
  }
  .step.running .step-time { color: var(--accent); font-weight: 500; }

  /* Artifacts */
  .art-layout {
    display: grid;
    grid-template-columns: 240px 1fr;
    border: 1px solid var(--border);
    border-radius: 10px;
    background: var(--surface);
    overflow: hidden;
    min-height: 440px;
    height: calc(100vh - 290px);
  }
  .art-list {
    border-right: 1px solid var(--border);
    overflow-y: auto;
    padding: 8px;
  }
  .art-group-label {
    font-size: 10.5px;
    font-weight: 600;
    text-transform: uppercase;
    letter-spacing: 0.06em;
    color: var(--text-3);
    padding: 8px 8px 4px;
  }
  .art-btn {
    width: 100%;
    text-align: left;
    border: none;
    background: transparent;
    color: var(--text-2);
    padding: 6px 9px;
    border-radius: 6px;
    cursor: pointer;
    font-size: 12.5px;
    display: block;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    transition: background 0.1s, color 0.1s;
  }
  .art-btn:hover { background: var(--surface-hover); color: var(--text); }
  .art-btn.active { background: var(--surface-active); color: var(--text); font-weight: 500; }
  .art-pane {
    display: flex;
    flex-direction: column;
    min-width: 0;
    min-height: 0;
  }
  .art-toolbar {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 9px 14px;
    border-bottom: 1px solid var(--border);
    font-size: 12px;
    color: var(--text-2);
  }
  .art-path {
    font-family: var(--mono);
    font-size: 11.5px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }
  .art-body {
    flex: 1;
    overflow: auto;
    padding: 18px 22px;
  }
  .art-body pre {
    margin: 0;
    white-space: pre-wrap;
    word-break: break-word;
    font-size: 12.5px;
    line-height: 1.55;
    font-family: var(--mono);
  }
  .art-body img { max-width: 100%; border-radius: 6px; border: 1px solid var(--border); }
  .art-body video { max-width: 100%; border-radius: 6px; }
  .art-body iframe { width: 100%; height: 100%; min-height: 360px; border: 1px solid var(--border); border-radius: 6px; background: #fff; }
  .md { max-width: 72ch; }
  .md h1 { font-size: 18px; margin: 4px 0 12px; letter-spacing: -0.015em; }
  .md h2 { font-size: 15px; margin: 18px 0 8px; padding-bottom: 4px; border-bottom: 1px solid var(--border); }
  .md h3 { font-size: 13.5px; margin: 14px 0 6px; }
  .md p { margin: 7px 0; line-height: 1.6; color: var(--text); }
  .md ul { margin: 6px 0 10px 20px; padding: 0; line-height: 1.6; }
  .md code { background: var(--surface-hover); padding: 1px 5px; border-radius: 4px; font-family: var(--mono); font-size: 12px; }
  .md pre { background: var(--bg); border: 1px solid var(--border); padding: 12px; border-radius: 7px; overflow-x: auto; margin: 10px 0; }
  .muted { color: var(--text-3); }
</style>
</head>
<body>
<header>
  <h1 class="brand">
    <span class="brand-mark">A</span>
    <span>Ai-SDLC Dashboard</span>
    <span class="crumb-sep">/</span>
    <span id="projName" class="proj-name">loading…</span>
  </h1>
  <div class="header-right">
    <span class="live-ind"><span class="pulse"></span>Live</span>
    <button class="icon-btn" id="themeBtn" type="button" onclick="toggleTheme()">Light</button>
  </div>
</header>
<main>
  <aside>
    <div class="aside-head"><span>Runs</span><span id="runCount" class="muted">0</span></div>
    <input id="runSearch" class="aside-search" type="search" placeholder="Filter runs…" oninput="renderSidebar()" style="display:none;" />
    <div class="run-list" id="runList"></div>
  </aside>
  <section class="content" id="content">
    <div class="inner"><div class="empty"><p>Loading project runs…</p></div></div>
  </section>
</main>
<script>
  let state = null;
  let selectedRun = null;
  let selectedTab = 'timeline';
  let selectedArtifact = null;
  let loadedArtifactKey = null;
  let lastRenderSig = '';

  const savedTheme = localStorage.getItem('ai-sdlc-theme') || 'dark';
  document.documentElement.setAttribute('data-theme', savedTheme);
  document.getElementById('themeBtn').textContent = savedTheme === 'dark' ? 'Light' : 'Dark';

  function toggleTheme() {
    const next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-theme', next);
    localStorage.setItem('ai-sdlc-theme', next);
    document.getElementById('themeBtn').textContent = next === 'dark' ? 'Light' : 'Dark';
  }

  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  }

  function copyText(text, btn) {
    navigator.clipboard && navigator.clipboard.writeText(text).then(() => {
      if (!btn) return;
      const prev = btn.textContent;
      btn.textContent = 'Copied';
      setTimeout(() => { btn.textContent = prev; }, 1200);
    });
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

  function stepIcon(status) {
    if (status === 'done') return '<svg width="11" height="11" viewBox="0 0 12 12" fill="none"><path d="M2.5 6.2L4.8 8.5L9.5 3.5" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>';
    if (status === 'failed') return '<svg width="10" height="10" viewBox="0 0 12 12" fill="none"><path d="M3 3L9 9M9 3L3 9" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg>';
    if (status === 'running') return '<span style="width:6px;height:6px;border-radius:50%;background:currentColor;"></span>';
    return '';
  }

  function renderMd(md) {
    const lines = md.split(/\\r?\\n/);
    let html = '', inCode = false, inList = false;
    for (const raw of lines) {
      if (raw.startsWith('\`\`\`')) {
        if (inList) { html += '</ul>'; inList = false; }
        html += inCode ? '</pre>' : '<pre>';
        inCode = !inCode;
        continue;
      }
      if (inCode) { html += esc(raw) + '\\n'; continue; }
      const line = esc(raw)
        .replace(/\`([^\`]+)\`/g, '<code>$1</code>')
        .replace(/\\*\\*([^*]+)\\*\\*/g, '<strong>$1</strong>');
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

  function currentArtifacts() {
    if (!state || !selectedRun) return [];
    const run = state.runs.find(r => r.run === selectedRun);
    if (!run) return [];
    return run.artifacts.length > 0 ? run.artifacts : state.sharedArtifacts;
  }

  function renderSidebar() {
    if (!state) return;
    document.getElementById('runCount').textContent = state.runs.length;
    const searchEl = document.getElementById('runSearch');
    searchEl.style.display = state.runs.length > 3 ? 'block' : 'none';
    const q = (searchEl.value || '').trim().toLowerCase();
    const list = state.runs.filter(r => !q || r.run.toLowerCase().includes(q) || (r.workflow || '').toLowerCase().includes(q));
    const el = document.getElementById('runList');
    if (list.length === 0) {
      el.innerHTML = '<div class="muted" style="padding:12px;font-size:12px;">' + (state.runs.length ? 'No matching runs' : 'No runs yet') + '</div>';
      return;
    }
    el.innerHTML = list.map(r => {
      const total = r.steps.reduce((a, s) => a + stepElapsed(s), 0);
      return '<div class="run-item ' + (r.run === selectedRun ? 'active' : '') + '" onclick="selectRun(\\'' + esc(r.run) + '\\')">' +
        '<div class="run-top"><span class="run-name"><span class="dot ' + esc(r.status) + '"></span>' + esc(r.run) + '</span>' +
        '<span class="muted" style="font-size:11px;font-variant-numeric:tabular-nums;">' + r.completedCount + '/' + r.totalSteps + '</span></div>' +
        '<div class="run-sub"><span>' + esc(r.activeStep ? r.activeStep.id : r.status) + '</span><span data-run-timer="' + esc(r.run) + '">' + fmtDur(total) + '</span></div>' +
      '</div>';
    }).join('');
  }

  async function openArtifact(relPath, force) {
    const artifacts = currentArtifacts();
    const meta = artifacts.find(a => a.path === relPath);
    const key = meta ? (meta.path + ':' + meta.size + ':' + meta.mtime) : relPath;
    selectedArtifact = relPath;
    document.querySelectorAll('.art-btn').forEach(b => b.classList.toggle('active', b.dataset.path === relPath));
    const pathEl = document.getElementById('artPath');
    if (pathEl) pathEl.textContent = '.ai-sdlc/' + relPath;
    const openLink = document.getElementById('artOpenLink');
    const url = '/api/artifact?path=' + encodeURIComponent(relPath);
    if (openLink) openLink.href = url;
    if (!force && loadedArtifactKey === key) return;
    loadedArtifactKey = key;

    const view = document.getElementById('artBody');
    if (!view) return;
    const lower = relPath.toLowerCase();
    if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp') || lower.endsWith('.gif')) {
      view.innerHTML = '<img src="' + url + '" alt="' + esc(relPath) + '" />';
    } else if (lower.endsWith('.mp4') || lower.endsWith('.webm')) {
      view.innerHTML = '<video controls src="' + url + '"></video>';
    } else if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      view.innerHTML = '<iframe src="' + url + '"></iframe>';
    } else {
      view.innerHTML = '<div class="muted">Loading…</div>';
      const res = await fetch(url);
      if (!res.ok) { view.innerHTML = '<div class="step-error">Could not load artifact.</div>'; return; }
      const text = await res.text();
      if (lower.endsWith('.md')) view.innerHTML = renderMd(text);
      else view.innerHTML = '<pre>' + esc(text) + '</pre>';
    }
  }

  function selectRun(name) {
    selectedRun = name;
    selectedArtifact = null;
    loadedArtifactKey = null;
    lastRenderSig = '';
    render();
  }

  function selectTab(tab) {
    selectedTab = tab;
    loadedArtifactKey = null;
    lastRenderSig = '';
    render();
  }

  function render() {
    if (!state) return;
    document.getElementById('projName').textContent = state.projectName;
    if (state.runs.length === 0) {
      renderSidebar();
      const content = document.getElementById('content');
      if (lastRenderSig !== 'empty') {
        lastRenderSig = 'empty';
        content.innerHTML = '<div class="inner"><div class="empty">' +
          '<h2>No runs yet</h2>' +
          '<p>Start a lifecycle run and its stages, live timing, and artifacts will appear here.</p>' +
          '<div class="cmd-box"><span>ai-sdlc start full-feature --name my-feature --feature my-feature</span>' +
          '<button class="icon-btn" type="button" onclick="copyText(\\'ai-sdlc start full-feature --name my-feature --feature my-feature\\', this)">Copy</button></div>' +
        '</div></div>';
      }
      return;
    }

    if (!selectedRun || !state.runs.some(r => r.run === selectedRun)) {
      selectedRun = state.runs[0].run;
    }
    renderSidebar();

    const run = state.runs.find(r => r.run === selectedRun);
    const artifacts = currentArtifacts();
    if (!selectedArtifact || !artifacts.some(a => a.path === selectedArtifact)) {
      selectedArtifact = artifacts[0] ? artifacts[0].path : null;
    }

    // Avoid rebuilding DOM on poll when only running elapsed time changed.
    const sig = JSON.stringify({
      run: run.run,
      tab: selectedTab,
      status: run.status,
      completed: run.completedCount,
      steps: run.steps.map(s => [s.id, s.status, s.round, s.summary, s.lastError, s.durationMs]),
      arts: artifacts.map(a => [a.path, a.size, a.mtime]),
      selArt: selectedArtifact
    });
    if (sig === lastRenderSig) return;
    lastRenderSig = sig;

    const totalMs = run.steps.reduce((a, s) => a + stepElapsed(s), 0);
    const pct = run.totalSteps > 0 ? Math.round((run.completedCount / run.totalSteps) * 100) : 0;

    let bodyHtml = '';
    if (selectedTab === 'timeline') {
      const stepsHtml = run.steps.map(s => {
        const el = stepElapsed(s);
        const compactTag = s.type === 'compact' ? '<span class="tag compact">compact</span>' : '';
        const roundTag = s.maxRounds > 1 ? '<span class="tag round">R' + (s.round || 0) + '/' + s.maxRounds + '</span>' : '';
        const summary = s.summary ? '<div class="step-summary">' + esc(s.summary) + '</div>' : '';
        const err = s.lastError ? '<div class="step-error">' + esc(s.lastError) + '</div>' : '';
        return '<div class="step ' + esc(s.status) + '">' +
          '<div class="step-rail"><div class="step-node">' + stepIcon(s.status) + '</div></div>' +
          '<div class="step-body">' +
            '<div class="step-title-row"><span class="step-title">' + esc(s.title) + '</span><span class="step-id">' + esc(s.id) + '</span>' + compactTag + roundTag + '</div>' +
            summary + err +
          '</div>' +
          '<div class="step-time" data-step-timer="' + esc(s.id) + '">' + (el > 0 || s.status === 'running' ? fmtDur(el) : '') + '</div>' +
        '</div>';
      }).join('');
      bodyHtml = '<div class="timeline">' + stepsHtml + '</div>';
    } else {
      const groups = {};
      for (const a of artifacts) {
        const g = a.category || 'other';
        if (!groups[g]) groups[g] = [];
        groups[g].push(a);
      }
      const order = ['design', 'plan', 'handoff', 'qa-report', 'qa', 'other'];
      const labels = { design: 'Design', plan: 'Plan', handoff: 'Handoffs', 'qa-report': 'QA Report', qa: 'QA Evidence', other: 'Other' };
      const listHtml = order.filter(g => groups[g]).map(g =>
        '<div class="art-group-label">' + labels[g] + '</div>' +
        groups[g].map(a =>
          '<button type="button" class="art-btn ' + (a.path === selectedArtifact ? 'active' : '') + '" data-path="' + esc(a.path) + '" onclick="openArtifact(\\'' + esc(a.path) + '\\', true)">' + esc(a.name) + '</button>'
        ).join('')
      ).join('') || '<div class="muted" style="padding:14px;font-size:12px;">No artifacts yet</div>';

      bodyHtml = '<div class="art-layout">' +
        '<div class="art-list">' + listHtml + '</div>' +
        '<div class="art-pane">' +
          '<div class="art-toolbar">' +
            '<span class="art-path" id="artPath">' + esc(selectedArtifact ? '.ai-sdlc/' + selectedArtifact : 'Select a file') + '</span>' +
            '<div style="display:flex;gap:6px;flex-shrink:0;">' +
              '<button type="button" class="icon-btn" onclick="selectedArtifact && copyText(\\'.ai-sdlc/\\' + selectedArtifact, this)">Copy path</button>' +
              '<a id="artOpenLink" class="icon-btn" style="text-decoration:none;" href="#" target="_blank">Open ↗</a>' +
            '</div>' +
          '</div>' +
          '<div class="art-body" id="artBody"><div class="muted">Select a file to preview.</div></div>' +
        '</div>' +
      '</div>';
    }

    const content = document.getElementById('content');
    const scrollTop = content.scrollTop;
    content.innerHTML = '<div class="inner">' +
      '<div class="run-head"><div>' +
        '<h2>' + esc(run.run) + '</h2>' +
        '<div class="meta-row">' +
          '<span>' + esc(run.workflow) + '</span>' +
          (run.branch ? '<code>' + esc(run.branch) + '</code>' : '') +
          (run.worktreePath ? '<span>Isolated worktree</span>' : '') +
        '</div>' +
      '</div><span class="status-badge ' + esc(run.status) + '"><span class="dot ' + esc(run.status) + '"></span>' + esc(run.status) + '</span></div>' +
      '<div class="progress-track"><div class="progress-fill ' + esc(run.status) + '" style="width:' + pct + '%"></div></div>' +
      '<div class="stat-strip">' +
        '<span>Stage <strong>' + esc(run.activeStep ? run.activeStep.id : (run.status === 'done' ? 'Complete' : run.status)) + '</strong></span>' +
        '<span>Progress <strong>' + run.completedCount + ' of ' + run.totalSteps + '</strong> (' + pct + '%)</span>' +
        '<span>Elapsed <strong id="totalTimer">' + fmtDur(totalMs) + '</strong></span>' +
      '</div>' +
      '<div class="tabs">' +
        '<button type="button" class="tab ' + (selectedTab === 'timeline' ? 'active' : '') + '" onclick="selectTab(\\'timeline\\')">Timeline</button>' +
        '<button type="button" class="tab ' + (selectedTab === 'artifacts' ? 'active' : '') + '" onclick="selectTab(\\'artifacts\\')">Artifacts<span class="tab-count">' + artifacts.length + '</span></button>' +
      '</div>' +
      bodyHtml +
    '</div>';
    content.scrollTop = scrollTop;

    if (selectedTab === 'artifacts' && selectedArtifact) {
      openArtifact(selectedArtifact, false);
    }
  }

  async function refresh() {
    try {
      const res = await fetch('/api/runs');
      if (!res.ok) return;
      state = await res.json();
      render();
    } catch {}
  }

  setInterval(() => {
    if (!state) return;
    for (const r of state.runs) {
      if (r.status !== 'running') continue;
      const totalMs = r.steps.reduce((a, s) => a + stepElapsed(s), 0);
      const sideEl = document.querySelector('[data-run-timer="' + r.run + '"]');
      if (sideEl) sideEl.textContent = fmtDur(totalMs);
      if (r.run === selectedRun) {
        const totalEl = document.getElementById('totalTimer');
        if (totalEl) totalEl.textContent = fmtDur(totalMs);
        for (const s of r.steps) {
          if (s.status !== 'running') continue;
          const cell = document.querySelector('[data-step-timer="' + s.id + '"]');
          if (cell) cell.textContent = fmtDur(stepElapsed(s));
        }
      }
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
