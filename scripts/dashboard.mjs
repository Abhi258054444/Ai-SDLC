#!/usr/bin/env node
// Local live dashboard for Ai-SDLC (single project, live runs, gate decisions, and embedded PTY terminal).
// Reads <project>/.ai-sdlc/runs/*/events.jsonl (and active worktrees) and serves artifacts strictly inside .ai-sdlc/.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { createRequire } from 'node:module';
import { execSync, spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const PLUGIN_ROOT = path.resolve(HERE, '..');
const require = createRequire(import.meta.url);

function resolveModulesRoot() {
  const candidates = [PLUGIN_ROOT];
  const cliLink = path.join(process.env.HOME || '', '.local', 'bin', 'ai-sdlc');
  try {
    if (fs.existsSync(cliLink)) {
      candidates.push(path.resolve(path.dirname(fs.realpathSync(cliLink)), '..'));
    }
  } catch { }
  for (const dir of candidates) {
    if (dir && fs.existsSync(path.join(dir, 'node_modules', 'node-pty'))) {
      return dir;
    }
  }
  return PLUGIN_ROOT;
}

const MODULES_ROOT = resolveModulesRoot();

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.htm': 'text/html; charset=utf-8',
  '.md': 'text/plain; charset=utf-8',
  '.txt': 'text/plain; charset=utf-8',
  '.log': 'text/plain; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.jsonl': 'text/plain; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.mp4': 'video/mp4',
  '.webm': 'video/webm',
};

const VENDOR_FILES = {
  '/vendor/xterm.js': path.join(MODULES_ROOT, 'node_modules', '@xterm', 'xterm', 'lib', 'xterm.js'),
  '/vendor/xterm.css': path.join(MODULES_ROOT, 'node_modules', '@xterm', 'xterm', 'css', 'xterm.css'),
  '/vendor/addon-fit.js': path.join(MODULES_ROOT, 'node_modules', '@xterm', 'addon-fit', 'lib', 'addon-fit.js'),
};

function ensureSpawnHelperExecutable() {
  try {
    const prebuildsDir = path.join(MODULES_ROOT, 'node_modules', 'node-pty', 'prebuilds');
    if (!fs.existsSync(prebuildsDir)) return;
    for (const entry of fs.readdirSync(prebuildsDir, { withFileTypes: true })) {
      if (!entry.isDirectory()) continue;
      const helper = path.join(prebuildsDir, entry.name, 'spawn-helper');
      if (fs.existsSync(helper)) {
        const mode = fs.statSync(helper).mode;
        if ((mode & 0o111) === 0) fs.chmodSync(helper, 0o755);
      }
    }
  } catch {
    // Best-effort permission fix for npm allowScripts environments.
  }
}

function loadNodePty() {
  ensureSpawnHelperExecutable();
  try {
    return require(path.join(MODULES_ROOT, 'node_modules', 'node-pty'));
  } catch {
    return null;
  }
}

const pty = loadNodePty();
const ptySessions = new Map();
let nextTermSeq = 1;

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

function isSafeName(name) {
  return typeof name === 'string' && /^[a-zA-Z0-9][a-zA-Z0-9._-]*$/.test(name);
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
  if (lower.includes('/specs/') || lower.startsWith('specs/')) return 'design';
  if (lower.includes('/plans/') || lower.startsWith('plans/')) return 'plan';
  if (lower.includes('handoff')) return 'handoff';
  if (lower.includes('/qa/') || lower.startsWith('qa/')) return 'qa';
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
          waiting: null,
          lastDecision: null,
        });
        orderFromEvents.push(ev.stepId);
      }
      const s = stepMap.get(ev.stepId);
      s.status = 'running';
      s.round = ev.round || s.round || 1;
      s.activeSince = ev.ts || null;
      s._startMs = tsMs;
      s.waiting = null;
    } else if (ev.type === 'step.waiting') {
      const s = stepMap.get(ev.stepId);
      if (s) {
        s.waiting = {
          question: ev.question || 'Decision needed',
          options: Array.isArray(ev.options) ? ev.options : ['Approve', 'Request changes'],
          artifact: ev.artifact || null,
          since: ev.ts || null,
        };
      }
    } else if (ev.type === 'step.decision') {
      const s = stepMap.get(ev.stepId);
      if (s) {
        s.waiting = null;
        s.lastDecision = {
          decision: ev.decision || '',
          by: ev.by || 'user',
          ts: ev.ts || null,
        };
      }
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
          waiting: null,
          lastDecision: null,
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
      s.waiting = null;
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
          status: existing.waiting ? 'waiting' : existing.status,
          round: existing.round,
          maxRounds: def.maxRounds || 1,
          durationMs: existing.durationMs,
          activeSince: existing.activeSince,
          rejections: existing.rejections,
          summary: existing.summary,
          lastError: existing.lastError,
          waiting: existing.waiting,
          lastDecision: existing.lastDecision,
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
          waiting: null,
          lastDecision: null,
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
        status: s.waiting ? 'waiting' : s.status,
        round: s.round,
        maxRounds: s.maxRounds,
        durationMs: s.durationMs,
        activeSince: s.activeSince,
        rejections: s.rejections,
        summary: s.summary,
        lastError: s.lastError,
        waiting: s.waiting,
        lastDecision: s.lastDecision,
        requireFiles: s.requireFiles,
      });
    }
  }

  const waitingStep = steps.find((s) => s.status === 'waiting') || null;
  const activeStep = waitingStep || steps.find((s) => s.status === 'running') || null;
  const failedBlocked = steps.find((s) => s.status === 'failed' && s.round >= s.maxRounds) || null;
  const allDone = steps.length > 0 && steps.every((s) => s.status === 'done');
  const overallStatus = waitingStep
    ? 'waiting'
    : activeStep
      ? 'running'
      : failedBlocked
        ? 'blocked'
        : allDone
          ? 'done'
          : 'idle';

  const completedCount = steps.filter((s) => s.status === 'done').length;
  const totalDurationMs = steps.reduce((acc, s) => acc + (s.durationMs || 0), 0);

  // Discover artifacts under <project>/.ai-sdlc/ AND active <worktree>/.ai-sdlc/.
  const byPath = new Map();
  const rootFiles = listFilesRecursive(aiDir, aiDir, 4).filter((f) => !f.path.startsWith('worktrees/'));
  for (const f of rootFiles) byPath.set(f.path, f);
  if (worktreePath && fs.existsSync(path.join(worktreePath, '.ai-sdlc'))) {
    const wtAiDir = path.join(worktreePath, '.ai-sdlc');
    for (const f of listFilesRecursive(wtAiDir, wtAiDir, 4)) {
      byPath.set(f.path, f);
    }
  }

  const feature = String(vars.feature || runDirName);
  const runPrefix = `runs/${runDirName}/`;
  const qaPrefix = `qa/${feature}/`;
  const specName = `${feature}-design.md`;
  const planName = `${feature}.md`;

  const artifacts = Array.from(byPath.values())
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
    waiting: waitingStep && waitingStep.waiting ? { stepId: waitingStep.id, title: waitingStep.title, ...waitingStep.waiting } : null,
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

  const waitingCount = runs.filter((r) => r.status === 'waiting').length;

  return {
    projectName: path.basename(projectDir),
    projectDir,
    generatedAt: new Date().toISOString(),
    waitingCount,
    terminalAvailable: Boolean(pty),
    runs,
    sharedArtifacts,
  };
}

function resolveArtifactFile(projectDir, aiDir, rel, runName) {
  if (!rel) return null;
  if (runName && isSafeName(runName)) {
    const runData = buildRunSummary(projectDir, aiDir, runName);
    if (runData && runData.worktreePath) {
      const wtAiDir = path.resolve(runData.worktreePath, '.ai-sdlc');
      const wtPrefix = wtAiDir.endsWith(path.sep) ? wtAiDir : wtAiDir + path.sep;
      const wtResolved = path.resolve(wtAiDir, rel);
      if (wtResolved.startsWith(wtPrefix) && fs.existsSync(wtResolved) && fs.statSync(wtResolved).isFile()) {
        return wtResolved;
      }
    }
  }
  const allowedPrefix = aiDir.endsWith(path.sep) ? aiDir : aiDir + path.sep;
  const resolved = path.resolve(aiDir, rel);
  if (resolved.startsWith(allowedPrefix) && fs.existsSync(resolved) && fs.statSync(resolved).isFile()) {
    return resolved;
  }
  return null;
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.on('data', (chunk) => {
      raw += chunk.toString('utf8');
      if (raw.length > 1024 * 1024) {
        req.destroy();
        reject(new Error('Body too large'));
      }
    });
    req.on('end', () => {
      try {
        resolve(raw ? JSON.parse(raw) : {});
      } catch (err) {
        reject(err);
      }
    });
    req.on('error', reject);
  });
}

// ---- Pure-Node RFC 6455 WebSocket helpers (no ws dependency) ----
function sendWsFrame(socket, opcode, payloadBuf) {
  if (socket.destroyed || !socket.writable) return;
  const len = payloadBuf.length;
  let header;
  if (len < 126) {
    header = Buffer.alloc(2);
    header[0] = 0x80 | opcode;
    header[1] = len;
  } else if (len < 65536) {
    header = Buffer.alloc(4);
    header[0] = 0x80 | opcode;
    header[1] = 126;
    header.writeUInt16BE(len, 2);
  } else {
    header = Buffer.alloc(10);
    header[0] = 0x80 | opcode;
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(len), 2);
  }
  socket.write(Buffer.concat([header, payloadBuf]));
}

function sendWsJson(socket, obj) {
  sendWsFrame(socket, 0x1, Buffer.from(JSON.stringify(obj), 'utf8'));
}

function attachWsDecoder(socket, onMessage, onClose) {
  let buf = Buffer.alloc(0);
  socket.on('data', (chunk) => {
    buf = Buffer.concat([buf, chunk]);
    while (buf.length >= 2) {
      const b0 = buf[0];
      const b1 = buf[1];
      const opcode = b0 & 0x0f;
      const masked = (b1 & 0x80) !== 0;
      let payloadLen = b1 & 0x7f;
      let offset = 2;
      if (payloadLen === 126) {
        if (buf.length < 4) return;
        payloadLen = buf.readUInt16BE(2);
        offset = 4;
      } else if (payloadLen === 127) {
        if (buf.length < 10) return;
        payloadLen = Number(buf.readBigUInt64BE(2));
        offset = 10;
      }
      const maskLen = masked ? 4 : 0;
      if (buf.length < offset + maskLen + payloadLen) return;
      const maskKey = masked ? buf.subarray(offset, offset + 4) : null;
      offset += maskLen;
      const payload = Buffer.from(buf.subarray(offset, offset + payloadLen));
      buf = buf.subarray(offset + payloadLen);
      if (masked && maskKey) {
        for (let i = 0; i < payload.length; i += 1) {
          payload[i] ^= maskKey[i % 4];
        }
      }
      if (opcode === 0x8) {
        sendWsFrame(socket, 0x8, Buffer.alloc(0));
        socket.end();
        onClose();
        return;
      }
      if (opcode === 0x9) {
        sendWsFrame(socket, 0xA, payload);
        continue;
      }
      if (opcode === 0x1 || opcode === 0x0) {
        onMessage(payload.toString('utf8'));
      }
    }
  });
  socket.on('close', onClose);
  socket.on('error', onClose);
}

function createTerminalSession(projectDir, aiDir, opts = {}) {
  if (!pty) {
    throw new Error('node-pty is not available. Run npm install in the Ai-SDLC plugin folder.');
  }
  const tool = ['codex', 'claude', 'opencode', 'zsh'].includes(opts.tool) ? opts.tool : 'zsh';
  const runName = opts.run && isSafeName(opts.run) ? opts.run : null;
  let cwd = projectDir;
  if (runName) {
    const summary = buildRunSummary(projectDir, aiDir, runName);
    if (summary && summary.worktreePath && fs.existsSync(summary.worktreePath)) {
      cwd = summary.worktreePath;
    }
  }
  const shell = process.env.SHELL || '/bin/zsh';
  const cols = Number.isInteger(opts.cols) && opts.cols > 10 ? opts.cols : 100;
  const rows = Number.isInteger(opts.rows) && opts.rows > 4 ? opts.rows : 24;
  const id = `term-${nextTermSeq++}`;
  const label = runName ? `${tool} (${runName})` : tool;

  const term = pty.spawn(shell, ['-il'], {
    name: 'xterm-256color',
    cols,
    rows,
    cwd,
    env: { ...process.env, TERM: 'xterm-256color' },
  });

  const session = {
    id,
    tool,
    label,
    run: runName,
    cwd,
    pid: term.pid,
    alive: true,
    exitCode: null,
    scrollback: '',
    clients: new Set(),
    term,
  };

  term.onData((data) => {
    session.scrollback += data;
    if (session.scrollback.length > 65536) {
      session.scrollback = session.scrollback.slice(-65536);
    }
    for (const client of session.clients) {
      sendWsJson(client, { type: 'data', data });
    }
  });

  term.onExit(({ exitCode }) => {
    session.alive = false;
    session.exitCode = exitCode;
    for (const client of session.clients) {
      sendWsJson(client, { type: 'exit', exitCode });
    }
  });

  if (tool !== 'zsh') {
    setTimeout(() => {
      if (session.alive) {
        term.write(`${tool}\r`);
      }
    }, 250);
  }

  ptySessions.set(id, session);
  return session;
}

function serializeTerm(s) {
  return {
    id: s.id,
    tool: s.tool,
    label: s.label,
    run: s.run,
    cwd: s.cwd,
    pid: s.pid,
    alive: s.alive,
    exitCode: s.exitCode,
  };
}

function renderDashboardHtml() {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Ai-SDLC Dashboard</title>
<link rel="stylesheet" href="/vendor/xterm.css" />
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
    --warn: #f59e0b;
    --warn-soft: rgba(245, 158, 11, 0.14);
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
    --warn: #d97706;
    --warn-soft: rgba(217, 119, 6, 0.12);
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
    overflow: hidden;
  }
  header {
    height: 50px;
    flex-shrink: 0;
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 0 18px;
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
  .header-right { display: flex; align-items: center; gap: 8px; }
  .live-ind { display: inline-flex; align-items: center; gap: 6px; font-size: 12px; color: var(--text-2); margin-right: 4px; }
  .pulse { width: 6px; height: 6px; border-radius: 50%; background: var(--ok); animation: pulse 2.2s ease-in-out infinite; }
  .alert-pill {
    display: none;
    align-items: center;
    gap: 6px;
    padding: 4px 10px;
    border-radius: 999px;
    background: var(--warn-soft);
    color: var(--warn);
    font-size: 12px;
    font-weight: 600;
    border: 1px solid rgba(245, 158, 11, 0.35);
    animation: pulse 1.8s ease-in-out infinite;
  }
  .alert-pill.visible { display: inline-flex; }
  @keyframes pulse {
    0%, 100% { opacity: 1; transform: scale(1); }
    50% { opacity: 0.55; transform: scale(0.95); }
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
  .icon-btn.primary { background: var(--accent); color: #fff; border-color: transparent; font-weight: 500; }
  .icon-btn.primary:hover { filter: brightness(1.08); }
  .icon-btn.warn { background: var(--warn); color: #111; border-color: transparent; font-weight: 600; }
  .icon-btn.warn:hover { filter: brightness(1.08); }

  .workspace {
    flex: 1;
    display: flex;
    flex-direction: column;
    min-height: 0;
  }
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
    padding: 12px 16px 8px;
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
  .run-item.waiting { border: 1px solid rgba(245, 158, 11, 0.35); background: var(--warn-soft); }
  .run-top { display: flex; align-items: center; justify-content: space-between; gap: 8px; font-size: 13px; font-weight: 500; }
  .run-name { display: flex; align-items: center; gap: 8px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .run-sub {
    margin-top: 3px;
    padding-left: 16px;
    display: flex;
    justify-content: space-between;
    font-size: 11.5px;
    color: var(--text-3);
    font-variant-numeric: tabular-nums;
  }
  .dot { width: 7px; height: 7px; border-radius: 50%; flex-shrink: 0; background: var(--text-3); }
  .dot.done { background: var(--ok); }
  .dot.running { background: var(--accent); box-shadow: 0 0 0 3px var(--accent-soft); }
  .dot.waiting { background: var(--warn); box-shadow: 0 0 0 3px var(--warn-soft); }
  .dot.failed, .dot.blocked { background: var(--bad); }

  .content { overflow-y: auto; padding: 24px 32px 36px; min-width: 0; }
  .inner { max-width: 980px; margin: 0 auto; }

  .empty { max-width: 500px; margin: 72px auto 0; text-align: center; }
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

  /* Decision Banner */
  .decision-card {
    background: var(--warn-soft);
    border: 1px solid rgba(245, 158, 11, 0.4);
    border-radius: 10px;
    padding: 14px 16px;
    margin-bottom: 18px;
  }
  .decision-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin-bottom: 8px;
  }
  .decision-title {
    font-weight: 600;
    color: var(--warn);
    display: flex;
    align-items: center;
    gap: 8px;
    font-size: 13px;
  }
  .decision-q { font-size: 14px; font-weight: 500; margin-bottom: 12px; color: var(--text); }
  .decision-actions { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }
  .decision-input {
    flex: 1;
    min-width: 200px;
    height: 30px;
    padding: 0 10px;
    border-radius: 6px;
    border: 1px solid var(--border-strong);
    background: var(--surface);
    color: var(--text);
    font-size: 12.5px;
    outline: none;
  }
  .decision-input:focus { border-color: var(--warn); }
  .decision-meta {
    margin-top: 9px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 10px;
    font-size: 11.5px;
    color: var(--text-2);
  }

  .run-head { display: flex; align-items: flex-start; justify-content: space-between; gap: 16px; margin-bottom: 12px; }
  .run-head h2 { margin: 0; font-size: 21px; font-weight: 600; letter-spacing: -0.02em; }
  .meta-row { margin-top: 6px; display: flex; flex-wrap: wrap; gap: 8px 14px; font-size: 12.5px; color: var(--text-2); }
  .meta-row code { font-family: var(--mono); font-size: 11.5px; color: var(--text); background: var(--surface-hover); padding: 1px 6px; border-radius: 4px; }
  .status-badge {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-size: 11.5px;
    font-weight: 600;
    padding: 4px 10px;
    border-radius: 999px;
    text-transform: capitalize;
    background: var(--surface-hover);
    color: var(--text-2);
    flex-shrink: 0;
  }
  .status-badge.running { background: var(--accent-soft); color: var(--accent); }
  .status-badge.waiting { background: var(--warn-soft); color: var(--warn); }
  .status-badge.done { background: var(--ok-soft); color: var(--ok); }
  .status-badge.blocked, .status-badge.failed { background: var(--bad-soft); color: var(--bad); }

  .progress-track { width: 100%; height: 4px; background: var(--surface-active); border-radius: 999px; overflow: hidden; margin: 12px 0; }
  .progress-fill { height: 100%; background: var(--accent); border-radius: 999px; transition: width 0.3s ease; }
  .progress-fill.waiting { background: var(--warn); }
  .progress-fill.done { background: var(--ok); }
  .progress-fill.blocked { background: var(--bad); }

  .stat-strip { display: flex; flex-wrap: wrap; gap: 22px; font-size: 12.5px; color: var(--text-2); margin-bottom: 18px; font-variant-numeric: tabular-nums; }
  .stat-strip strong { color: var(--text); font-weight: 600; }

  .tabs { display: inline-flex; gap: 4px; border-bottom: 1px solid var(--border); width: 100%; margin-bottom: 16px; }
  .tab { border: none; background: transparent; color: var(--text-2); font-size: 13px; font-weight: 500; padding: 8px 4px 10px; margin-right: 18px; cursor: pointer; position: relative; }
  .tab:hover { color: var(--text); }
  .tab.active { color: var(--text); }
  .tab.active::after { content: ""; position: absolute; left: 0; right: 0; bottom: -1px; height: 2px; background: var(--text); border-radius: 2px; }
  .tab-count { margin-left: 5px; font-size: 11px; color: var(--text-3); font-variant-numeric: tabular-nums; }

  /* Timeline */
  .timeline { display: flex; flex-direction: column; }
  .step { display: grid; grid-template-columns: 28px 1fr auto; gap: 0 12px; align-items: start; position: relative; padding-bottom: 16px; }
  .step:last-child { padding-bottom: 4px; }
  .step-rail { display: flex; flex-direction: column; align-items: center; height: 100%; position: relative; }
  .step:not(:last-child) .step-rail::after { content: ""; position: absolute; top: 22px; bottom: -16px; width: 1px; background: var(--border); }
  .step.done:not(:last-child) .step-rail::after { background: var(--ok-soft); }
  .step-node {
    width: 20px; height: 20px; border-radius: 50%; display: flex; align-items: center; justify-content: center;
    background: var(--bg); border: 1.5px solid var(--border-strong); color: var(--text-3); z-index: 1; margin-top: 1px;
  }
  .step.done .step-node { border-color: var(--ok); background: var(--ok-soft); color: var(--ok); }
  .step.running .step-node { border-color: var(--accent); background: var(--accent-soft); color: var(--accent); box-shadow: 0 0 0 4px var(--accent-soft); }
  .step.waiting .step-node { border-color: var(--warn); background: var(--warn-soft); color: var(--warn); box-shadow: 0 0 0 4px var(--warn-soft); }
  .step.failed .step-node { border-color: var(--bad); background: var(--bad-soft); color: var(--bad); }
  .step.pending .step-title { color: var(--text-2); }
  .step-body { min-width: 0; }
  .step-title-row { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
  .step-title { font-size: 13.5px; font-weight: 500; color: var(--text); }
  .step-id { font-family: var(--mono); font-size: 11px; color: var(--text-3); }
  .tag { font-size: 10.5px; font-weight: 600; padding: 1px 6px; border-radius: 4px; background: var(--surface-hover); color: var(--text-2); }
  .tag.compact { background: var(--compact-soft); color: var(--compact); }
  .tag.round { background: var(--accent-soft); color: var(--accent); font-variant-numeric: tabular-nums; }
  .tag.wait { background: var(--warn-soft); color: var(--warn); }
  .step-summary { margin-top: 4px; font-size: 12.5px; color: var(--text-2); line-height: 1.5; }
  .step-error { margin-top: 6px; font-size: 12px; color: var(--bad); background: var(--bad-soft); padding: 6px 10px; border-radius: 6px; }
  .step-time { font-family: var(--mono); font-size: 12px; color: var(--text-3); font-variant-numeric: tabular-nums; padding-top: 2px; white-space: nowrap; }
  .step.running .step-time { color: var(--accent); font-weight: 500; }
  .step.waiting .step-time { color: var(--warn); font-weight: 600; }

  /* Artifacts */
  .art-layout { display: grid; grid-template-columns: 230px 1fr; border: 1px solid var(--border); border-radius: 10px; background: var(--surface); overflow: hidden; min-height: 360px; height: 48vh; }
  .art-list { border-right: 1px solid var(--border); overflow-y: auto; padding: 8px; }
  .art-group-label { font-size: 10.5px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.06em; color: var(--text-3); padding: 8px 8px 4px; }
  .art-btn { width: 100%; text-align: left; border: none; background: transparent; color: var(--text-2); padding: 6px 9px; border-radius: 6px; cursor: pointer; font-size: 12.5px; display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .art-btn:hover { background: var(--surface-hover); color: var(--text); }
  .art-btn.active { background: var(--surface-active); color: var(--text); font-weight: 500; }
  .art-pane { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
  .art-toolbar { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 9px 14px; border-bottom: 1px solid var(--border); font-size: 12px; color: var(--text-2); }
  .art-path { font-family: var(--mono); font-size: 11.5px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .art-body { flex: 1; overflow: auto; padding: 18px 22px; }
  .art-body pre { margin: 0; white-space: pre-wrap; word-break: break-word; font-size: 12.5px; line-height: 1.55; font-family: var(--mono); }
  .art-body img { max-width: 100%; border-radius: 6px; border: 1px solid var(--border); }
  .art-body video { max-width: 100%; border-radius: 6px; }
  .art-body iframe { width: 100%; height: 100%; min-height: 320px; border: 1px solid var(--border); border-radius: 6px; background: #fff; }
  .md { max-width: 72ch; }
  .md h1 { font-size: 18px; margin: 4px 0 12px; letter-spacing: -0.015em; }
  .md h2 { font-size: 15px; margin: 18px 0 8px; padding-bottom: 4px; border-bottom: 1px solid var(--border); }
  .md h3 { font-size: 13.5px; margin: 14px 0 6px; }
  .md p { margin: 7px 0; line-height: 1.6; color: var(--text); }
  .md ul { margin: 6px 0 10px 20px; padding: 0; line-height: 1.6; }
  .md code { background: var(--surface-hover); padding: 1px 5px; border-radius: 4px; font-family: var(--mono); font-size: 12px; }
  .md pre { background: var(--bg); border: 1px solid var(--border); padding: 12px; border-radius: 7px; overflow-x: auto; margin: 10px 0; }
  .muted { color: var(--text-3); }

  /* Interactive Terminal Dock */
  .term-resizer {
    height: 5px;
    background: var(--border);
    cursor: row-resize;
    flex-shrink: 0;
    transition: background 0.12s;
  }
  .term-resizer:hover { background: var(--accent); }
  .term-dock {
    height: 290px;
    min-height: 120px;
    flex-shrink: 0;
    background: #0c0c0f;
    border-top: 1px solid var(--border);
    display: flex;
    flex-direction: column;
  }
  .term-dock.collapsed { height: 36px; min-height: 36px; }
  .term-bar {
    height: 36px;
    flex-shrink: 0;
    display: flex;
    align-items: center;
    justify-content: space-between;
    padding: 0 12px;
    background: var(--surface);
    border-bottom: 1px solid var(--border);
    gap: 10px;
  }
  .term-tabs { display: flex; align-items: center; gap: 4px; overflow-x: auto; min-width: 0; }
  .term-tab {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 4px 10px;
    border-radius: 5px;
    font-size: 12px;
    color: var(--text-2);
    background: transparent;
    border: 1px solid transparent;
    cursor: pointer;
    white-space: nowrap;
  }
  .term-tab.active { background: var(--surface-active); color: var(--text); border-color: var(--border); }
  .term-tab-close { font-size: 13px; color: var(--text-3); margin-left: 2px; }
  .term-tab-close:hover { color: var(--bad); }
  .term-controls { display: flex; align-items: center; gap: 6px; flex-shrink: 0; }
  .term-cwd { font-family: var(--mono); font-size: 11px; color: var(--text-3); max-width: 240px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .term-stage { flex: 1; position: relative; min-height: 0; padding: 6px 10px; background: #0c0c0f; }
  .term-pane { position: absolute; inset: 6px 10px; display: none; }
  .term-pane.active { display: block; }
  .term-empty { height: 100%; display: flex; align-items: center; justify-content: center; gap: 10px; color: var(--text-2); font-size: 12.5px; }

  /* Visual Guide Page */
  .guide-hero { background: var(--surface); border: 1px solid var(--border); border-radius: 12px; padding: 20px 22px; margin-bottom: 18px; }
  .guide-hero h2 { margin: 0 0 6px; font-size: 20px; letter-spacing: -0.02em; }
  .guide-hero p { margin: 0; color: var(--text-2); font-size: 13px; }
  .guide-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(220px, 1fr)); gap: 12px; margin-bottom: 18px; }
  .guide-card { background: var(--surface); border: 1px solid var(--border); border-radius: 10px; padding: 14px 16px; }
  .guide-card h3 { margin: 0 0 6px; font-size: 13.5px; font-weight: 600; display: flex; align-items: center; gap: 6px; }
  .guide-card p { margin: 0 0 10px; font-size: 12.5px; color: var(--text-2); }
  .guide-cmd { display: flex; align-items: center; justify-content: space-between; gap: 8px; background: var(--bg); border: 1px solid var(--border); border-radius: 6px; padding: 6px 8px; font-family: var(--mono); font-size: 11.5px; }
  .guide-cmd span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .wf-pills { display: flex; gap: 6px; margin-bottom: 12px; flex-wrap: wrap; }
  .wf-pill { border: 1px solid var(--border); background: var(--surface); color: var(--text-2); border-radius: 999px; padding: 5px 12px; font-size: 12px; font-weight: 500; cursor: pointer; }
  .wf-pill.active { background: var(--accent-soft); color: var(--accent); border-color: var(--accent); }
  .guide-step-list { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 10px; margin-bottom: 18px; }
  .guide-step { background: var(--surface); border: 1px solid var(--border); border-radius: 8px; padding: 11px 13px; }
  .guide-step.gate { border-color: rgba(245, 158, 11, 0.45); background: var(--warn-soft); }
  .guide-step.compact { border-color: rgba(167, 139, 250, 0.4); }
  .guide-step-top { display: flex; align-items: center; justify-content: space-between; gap: 6px; margin-bottom: 4px; }
  .guide-step-num { font-family: var(--mono); font-size: 11px; color: var(--text-3); }
  .guide-step-title { font-size: 13px; font-weight: 600; color: var(--text); }
  .guide-step-desc { font-size: 12px; color: var(--text-2); }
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
    <span id="alertPill" class="alert-pill">Decision Needed</span>
    <span class="live-ind"><span class="pulse"></span>Live</span>
    <button class="icon-btn" id="guideBtn" type="button" onclick="toggleGuide()">Guide</button>
    <button class="icon-btn" id="notifyBtn" type="button" onclick="enableNotifications()">Alerts</button>
    <button class="icon-btn" id="termToggleBtn" type="button" onclick="toggleTerminalDock()">Terminal</button>
    <button class="icon-btn" id="themeBtn" type="button" onclick="toggleTheme()">Light</button>
  </div>
</header>
<div class="workspace">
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
  <div class="term-resizer" id="termResizer"></div>
  <section class="term-dock" id="termDock">
    <div class="term-bar">
      <div class="term-tabs" id="termTabs"><span class="muted" style="font-size:12px;">Interactive Terminal</span></div>
      <div class="term-controls">
        <span class="term-cwd" id="termCwd"></span>
        <button class="icon-btn primary" type="button" onclick="launchTerminal('codex')">+ Codex</button>
        <button class="icon-btn" type="button" onclick="launchTerminal('claude')">+ Claude</button>
        <button class="icon-btn" type="button" onclick="launchTerminal('opencode')">+ OpenCode</button>
        <button class="icon-btn" type="button" onclick="launchTerminal('zsh')">+ Shell</button>
        <button class="icon-btn" id="dockCollapseBtn" type="button" onclick="toggleTerminalDock()">Hide</button>
      </div>
    </div>
    <div class="term-stage" id="termStage">
      <div class="term-empty" id="termEmpty">
        <span>Click <strong>+ Codex</strong>, <strong>+ Claude</strong>, or <strong>+ Shell</strong> to start an interactive session in this run's worktree.</span>
      </div>
    </div>
  </section>
</div>
<script src="/vendor/xterm.js"></script>
<script src="/vendor/addon-fit.js"></script>
<script>
  let state = null;
  let selectedRun = null;
  let selectedTab = 'timeline';
  let selectedArtifact = null;
  let loadedArtifactKey = null;
  let lastRenderSig = '';
  let lastWaitingKey = '';
  let showGuide = false;
  let guideWorkflow = 'full-feature';

  const GUIDE_WORKFLOWS = {
    'full-feature': [
      { id: 'start-checks', title: '1. Start Checks', kind: 'step', desc: 'Run doctor.sh and read rules, profile, and qa-cases.' },
      { id: 'clean-and-branch', title: '2. Worktree & Branch', kind: 'step', desc: 'Creates .ai-sdlc/worktrees/<run> on feature/<topic> from baseBranch.' },
      { id: 'design', title: '3. Design Doc', kind: 'gate', desc: 'Gate 1: Figma full-board audit + .ai-sdlc/specs/<feature>-design.md.' },
      { id: 'plan-and-tests', title: '4. Plan + QA Cases', kind: 'gate', desc: 'Gate 2: .ai-sdlc/plans/<feature>.md + frozen test-cases.md.' },
      { id: 'compact-after-plan', title: '5. Compact (Plan)', kind: 'compact', desc: 'Saves handoff-after-plan.md before implementation.' },
      { id: 'implement', title: '6. Build Tasks', kind: 'step', desc: 'Subagent-driven build + visual checks on phone & tablet.' },
      { id: 'compact-after-implement', title: '7. Compact (Build)', kind: 'compact', desc: 'Saves handoff-after-implement.md before final review.' },
      { id: 'final-review', title: '8. Final Review', kind: 'step', desc: 'Whole-branch CP-nn PASS|FAIL|N/A code review.' },
      { id: 'compact-after-review', title: '9. Compact (Review)', kind: 'compact', desc: 'Saves handoff-after-review.md before QA loop.' },
      { id: 'qa-loop', title: '10. Emulator QA Loop', kind: 'gate', desc: 'Up to 10 rounds; Smart Pause alerts dashboard on blockers; debug mode at 2 reopens.' },
      { id: 'final-verify', title: '11. Final Verify', kind: 'step', desc: 'Clean git diff check + unit tests, build, and lint.' },
      { id: 'qa-report', title: '12. HTML QA Report', kind: 'step', desc: 'Builds .ai-sdlc/qa/<feature>/qa-report.html with media.' },
      { id: 'finish', title: '13. Clean Finish', kind: 'step', desc: 'Creates backup branch, soft-resets, unstages .ai-sdlc/ (no push).' }
    ],
    'quick-fix': [
      { id: 'start-checks', title: '1. Start Checks', kind: 'step', desc: 'Run doctor.sh and read rules + test environment.' },
      { id: 'diagnose', title: '2. Diagnose', kind: 'step', desc: 'Reproduce bug and confirm root cause before editing.' },
      { id: 'fix', title: '3. Minimal Fix', kind: 'step', desc: 'Apply clean fix following code-practices.md.' },
      { id: 'review', title: '4. Scoped Review', kind: 'step', desc: 'CP-nn review (max 3 rounds).' },
      { id: 'verify', title: '5. Verify', kind: 'step', desc: 'Run tests, build, lint, and check git diff.' },
      { id: 'finish', title: '6. Hand Off', kind: 'step', desc: 'Summarize root cause, changed files, and test output.' }
    ],
    'qa-only': [
      { id: 'start-checks', title: '1. Start Checks', kind: 'step', desc: 'Run doctor.sh and read QA rules + qa-cases.md.' },
      { id: 'preflight', title: '2. Preflight', kind: 'step', desc: 'Build, install debug app, check emulator & test account.' },
      { id: 'qa-run', title: '3. Run QA Cases', kind: 'step', desc: 'Execute TCs, QA-nn, and AR-nn into qa-results.jsonl.' },
      { id: 'qa-report', title: '4. HTML Report', kind: 'step', desc: 'Generate .ai-sdlc/qa/<feature>/qa-report.html.' }
    ]
  };

  function toggleGuide() {
    showGuide = !showGuide;
    document.getElementById('guideBtn').classList.toggle('primary', showGuide);
    lastRenderSig = '';
    render();
  }

  function setGuideWf(wf) {
    guideWorkflow = wf;
    lastRenderSig = '';
    render();
  }

  function renderGuideHtml() {
    const steps = GUIDE_WORKFLOWS[guideWorkflow] || [];
    const cards = [
      { title: '1. Initialize Project', desc: 'Creates .ai-sdlc/, config.json (worktrees enabled), and AGENTS.md.', cmd: 'ai-sdlc setup' },
      { title: '2. Launch Codex in Terminal', desc: 'Click + Codex below to open an interactive session in your active worktree.', cmd: 'sdlc-lifecycle <feature> Figma: <url>' },
      { title: '3. Approve Gates Here', desc: 'When an agent pauses at Gate 1, Gate 2, or Smart Pause, approve right at the top banner.', cmd: 'ai-sdlc wait design --run <name> --question "..."' },
      { title: '4. Resume Anytime', desc: 'Continue across Codex, Claude Code, OpenCode, or Antigravity without losing state.', cmd: 'sdlc-lifecycle resume' }
    ];
    return '<div class="inner">' +
      '<div class="guide-hero"><h2>How to Use Ai-SDLC</h2><p>Every feature runs inside an isolated git worktree under <code>.ai-sdlc/worktrees/&lt;run&gt;/</code>, tracks steps live in <code>events.jsonl</code>, alerts you here for Gate approvals, and includes an embedded interactive terminal below.</p></div>' +
      '<div class="guide-grid">' + cards.map(c =>
        '<div class="guide-card"><h3>' + esc(c.title) + '</h3><p>' + esc(c.desc) + '</p>' +
        '<div class="guide-cmd"><span>' + esc(c.cmd) + '</span><button class="icon-btn" type="button" onclick="copyText(\\'' + esc(c.cmd) + '\\', this)">Copy</button></div></div>'
      ).join('') + '</div>' +
      '<div class="wf-pills">' +
        Object.keys(GUIDE_WORKFLOWS).map(k =>
          '<button type="button" class="wf-pill ' + (guideWorkflow === k ? 'active' : '') + '" onclick="setGuideWf(\\'' + k + '\\')">' + k + ' (' + GUIDE_WORKFLOWS[k].length + ' steps)</button>'
        ).join('') +
      '</div>' +
      '<div class="guide-step-list">' + steps.map(s =>
        '<div class="guide-step ' + s.kind + '">' +
          '<div class="guide-step-top"><span class="guide-step-title">' + esc(s.title) + '</span>' +
          (s.kind === 'gate' ? '<span class="tag wait">gate / decision</span>' : (s.kind === 'compact' ? '<span class="tag compact">compact</span>' : '<span class="tag">' + esc(s.id) + '</span>')) +
          '</div>' +
          '<div class="guide-step-desc">' + esc(s.desc) + '</div>' +
        '</div>'
      ).join('') + '</div>' +
      '<div class="guide-card"><h3>Codex Auto-Approve &amp; Worktree Checklist</h3>' +
        '<p>1) <code>~/.codex/config.toml</code> has <code>approval_policy = "never"</code> and <code>sandbox_mode = "danger-full-access"</code> (so <code>git</code> &amp; Gradle never block).<br/>' +
        '2) <code>.ai-sdlc/config.json</code> has <code>"useWorktree": true</code> (isolates each run in <code>.ai-sdlc/worktrees/&lt;run&gt;/</code>).<br/>' +
        '3) Click <strong>Alerts</strong> in the header to get desktop notifications whenever an agent pauses for your decision.</p>' +
      '</div>' +
    '</div>';
  }

  const terms = new Map();
  let activeTermId = null;
  let dockCollapsed = false;

  const savedTheme = localStorage.getItem('ai-sdlc-theme') || 'dark';
  document.documentElement.setAttribute('data-theme', savedTheme);
  document.getElementById('themeBtn').textContent = savedTheme === 'dark' ? 'Light' : 'Dark';

  function toggleTheme() {
    const next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-theme', next);
    localStorage.setItem('ai-sdlc-theme', next);
    document.getElementById('themeBtn').textContent = next === 'dark' ? 'Light' : 'Dark';
  }

  function enableNotifications() {
    if (!('Notification' in window)) return;
    Notification.requestPermission().then(p => {
      document.getElementById('notifyBtn').textContent = p === 'granted' ? 'Alerts On' : 'Alerts';
    });
  }
  if ('Notification' in window && Notification.permission === 'granted') {
    document.getElementById('notifyBtn').textContent = 'Alerts On';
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
    if ((s.status === 'running' || s.status === 'waiting') && s.activeSince) {
      const start = Date.parse(s.activeSince);
      if (start) ms += Math.max(0, Date.now() - start);
    }
    return ms;
  }

  function stepIcon(status) {
    if (status === 'done') return '<svg width="11" height="11" viewBox="0 0 12 12" fill="none"><path d="M2.5 6.2L4.8 8.5L9.5 3.5" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>';
    if (status === 'failed') return '<svg width="10" height="10" viewBox="0 0 12 12" fill="none"><path d="M3 3L9 9M9 3L3 9" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/></svg>';
    if (status === 'waiting') return '<span style="font-size:9px;font-weight:700;">!</span>';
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

  function viewArtifact(relPath) {
    selectedTab = 'artifacts';
    selectedArtifact = relPath;
    loadedArtifactKey = null;
    lastRenderSig = '';
    render();
  }

  async function submitDecision(runName, stepId, decision) {
    if (!decision || !String(decision).trim()) return;
    const sendCb = document.getElementById('sendToTermCb');
    const sendToTerminal = sendCb ? sendCb.checked : true;
    await fetch('/api/decide', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        run: runName,
        stepId,
        decision: String(decision).trim(),
        sendToTerminal,
        terminalId: activeTermId,
      }),
    });
    await refresh();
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
      const subLabel = r.status === 'waiting' ? 'Decision needed' : (r.activeStep ? r.activeStep.id : r.status);
      return '<div class="run-item ' + (r.run === selectedRun ? 'active' : '') + ' ' + (r.status === 'waiting' ? 'waiting' : '') + '" onclick="selectRun(\\'' + esc(r.run) + '\\')">' +
        '<div class="run-top"><span class="run-name"><span class="dot ' + esc(r.status) + '"></span>' + esc(r.run) + '</span>' +
        '<span class="muted" style="font-size:11px;font-variant-numeric:tabular-nums;">' + r.completedCount + '/' + r.totalSteps + '</span></div>' +
        '<div class="run-sub"><span>' + esc(subLabel) + '</span><span data-run-timer="' + esc(r.run) + '">' + fmtDur(total) + '</span></div>' +
      '</div>';
    }).join('');
  }

  async function openArtifact(relPath, force) {
    const artifacts = currentArtifacts();
    const meta = artifacts.find(a => a.path === relPath);
    const key = (selectedRun || '') + ':' + (meta ? (meta.path + ':' + meta.size + ':' + meta.mtime) : relPath);
    selectedArtifact = relPath;
    document.querySelectorAll('.art-btn').forEach(b => b.classList.toggle('active', b.dataset.path === relPath));
    const pathEl = document.getElementById('artPath');
    if (pathEl) pathEl.textContent = '.ai-sdlc/' + relPath;
    const openLink = document.getElementById('artOpenLink');
    const url = '/api/artifact?path=' + encodeURIComponent(relPath) + (selectedRun ? '&run=' + encodeURIComponent(selectedRun) : '');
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
    showGuide = false;
    document.getElementById('guideBtn').classList.remove('primary');
    selectedRun = name;
    selectedArtifact = null;
    loadedArtifactKey = null;
    lastRenderSig = '';
    render();
  }

  function selectTab(tab) {
    showGuide = false;
    document.getElementById('guideBtn').classList.remove('primary');
    selectedTab = tab;
    loadedArtifactKey = null;
    lastRenderSig = '';
    render();
  }

  function render() {
    if (!state) return;
    document.getElementById('projName').textContent = state.projectName;

    const waitingRuns = state.runs.filter(r => r.status === 'waiting');
    const pill = document.getElementById('alertPill');
    if (waitingRuns.length > 0) {
      pill.textContent = waitingRuns.length + ' Decision Needed';
      pill.classList.add('visible');
      document.title = '(' + waitingRuns.length + ') Decision Needed — Ai-SDLC';
      const wk = waitingRuns.map(r => r.run + ':' + r.waiting.stepId + ':' + (r.waiting.since || '')).join('|');
      if (wk !== lastWaitingKey) {
        lastWaitingKey = wk;
        if ('Notification' in window && Notification.permission === 'granted') {
          const first = waitingRuns[0];
          new Notification('Ai-SDLC: Decision Needed (' + first.run + ')', { body: first.waiting.question });
        }
      }
    } else {
      pill.classList.remove('visible');
      document.title = 'Ai-SDLC Dashboard';
      lastWaitingKey = '';
    }

    if (showGuide) {
      renderSidebar();
      const sig = 'guide:' + guideWorkflow;
      if (lastRenderSig !== sig) {
        lastRenderSig = sig;
        document.getElementById('content').innerHTML = renderGuideHtml();
      }
      return;
    }

    if (state.runs.length === 0) {
      renderSidebar();
      const content = document.getElementById('content');
      if (lastRenderSig !== 'empty') {
        lastRenderSig = 'empty';
        content.innerHTML = '<div class="inner"><div class="empty">' +
          '<h2>No runs yet</h2>' +
          '<p>Click <strong>+ Codex</strong> in the terminal below or run <code>ai-sdlc start</code>, and your worktree, stages, gates, and artifacts will appear here.</p>' +
          '<div style="display:flex;gap:8px;justify-content:center;flex-wrap:wrap;">' +
            '<div class="cmd-box"><span>ai-sdlc start full-feature --name my-feature --feature my-feature</span>' +
            '<button class="icon-btn" type="button" onclick="copyText(\\'ai-sdlc start full-feature --name my-feature --feature my-feature\\', this)">Copy</button></div>' +
            '<button class="icon-btn primary" type="button" onclick="toggleGuide()">Open Visual Guide</button>' +
          '</div>' +
        '</div></div>';
      }
      return;
    }

    if (!selectedRun || !state.runs.some(r => r.run === selectedRun)) {
      selectedRun = (waitingRuns[0] || state.runs[0]).run;
    }
    renderSidebar();

    const run = state.runs.find(r => r.run === selectedRun);
    const artifacts = currentArtifacts();
    if (!selectedArtifact || !artifacts.some(a => a.path === selectedArtifact)) {
      selectedArtifact = artifacts[0] ? artifacts[0].path : null;
    }

    const sig = JSON.stringify({
      run: run.run,
      tab: selectedTab,
      status: run.status,
      completed: run.completedCount,
      waiting: run.waiting,
      steps: run.steps.map(s => [s.id, s.status, s.round, s.summary, s.lastError, s.durationMs]),
      arts: artifacts.map(a => [a.path, a.size, a.mtime]),
      selArt: selectedArtifact
    });
    if (sig === lastRenderSig) return;
    lastRenderSig = sig;

    const totalMs = run.steps.reduce((a, s) => a + stepElapsed(s), 0);
    const pct = run.totalSteps > 0 ? Math.round((run.completedCount / run.totalSteps) * 100) : 0;

    let decisionHtml = '';
    if (run.waiting) {
      const opts = (run.waiting.options && run.waiting.options.length > 0) ? run.waiting.options : ['Approve', 'Request changes'];
      const optBtns = opts.map((opt, idx) =>
        '<button type="button" class="icon-btn ' + (idx === 0 ? 'warn' : '') + '" onclick="submitDecision(\\'' + esc(run.run) + '\\', \\'' + esc(run.waiting.stepId) + '\\', \\'' + esc(opt) + '\\')">' + esc(opt) + '</button>'
      ).join('');
      const artLink = run.waiting.artifact
        ? '<button type="button" class="icon-btn" onclick="viewArtifact(\\'' + esc(run.waiting.artifact) + '\\')">Review ' + esc(run.waiting.artifact) + '</button>'
        : '';
      decisionHtml = '<div class="decision-card">' +
        '<div class="decision-head"><span class="decision-title">Action Required — ' + esc(run.waiting.title) + ' (' + esc(run.waiting.stepId) + ')</span>' + artLink + '</div>' +
        '<div class="decision-q">' + esc(run.waiting.question) + '</div>' +
        '<div class="decision-actions">' +
          optBtns +
          '<input id="customDecisionInput" class="decision-input" type="text" placeholder="Or type custom feedback / answer…" onkeydown="if(event.key===\\'Enter\\') submitDecision(\\'' + esc(run.run) + '\\', \\'' + esc(run.waiting.stepId) + '\\', this.value)" />' +
          '<button type="button" class="icon-btn primary" onclick="submitDecision(\\'' + esc(run.run) + '\\', \\'' + esc(run.waiting.stepId) + '\\', document.getElementById(\\'customDecisionInput\\').value)">Send</button>' +
        '</div>' +
        '<div class="decision-meta">' +
          '<label style="display:inline-flex;align-items:center;gap:6px;cursor:pointer;"><input type="checkbox" id="sendToTermCb" checked /> Also type reply into active terminal</label>' +
          (run.waiting.since ? '<span>Waiting since ' + new Date(run.waiting.since).toLocaleTimeString() + '</span>' : '') +
        '</div>' +
      '</div>';
    }

    let bodyHtml = '';
    if (selectedTab === 'timeline') {
      const stepsHtml = run.steps.map(s => {
        const el = stepElapsed(s);
        const compactTag = s.type === 'compact' ? '<span class="tag compact">compact</span>' : '';
        const roundTag = s.maxRounds > 1 ? '<span class="tag round">R' + (s.round || 0) + '/' + s.maxRounds + '</span>' : '';
        const waitTag = s.status === 'waiting' ? '<span class="tag wait">decision needed</span>' : '';
        const summary = s.summary ? '<div class="step-summary">' + esc(s.summary) + '</div>' : '';
        const err = s.lastError ? '<div class="step-error">' + esc(s.lastError) + '</div>' : '';
        return '<div class="step ' + esc(s.status) + '">' +
          '<div class="step-rail"><div class="step-node">' + stepIcon(s.status) + '</div></div>' +
          '<div class="step-body">' +
            '<div class="step-title-row"><span class="step-title">' + esc(s.title) + '</span><span class="step-id">' + esc(s.id) + '</span>' + compactTag + roundTag + waitTag + '</div>' +
            summary + err +
          '</div>' +
          '<div class="step-time" data-step-timer="' + esc(s.id) + '">' + (el > 0 || s.status === 'running' || s.status === 'waiting' ? fmtDur(el) : '') + '</div>' +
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
      decisionHtml +
      '<div class="run-head"><div>' +
        '<h2>' + esc(run.run) + '</h2>' +
        '<div class="meta-row">' +
          '<span>' + esc(run.workflow) + '</span>' +
          (run.branch ? '<code>' + esc(run.branch) + '</code>' : '') +
          (run.worktreePath ? '<code>worktree: ' + esc(run.worktreePath) + '</code>' : '') +
        '</div>' +
      '</div><span class="status-badge ' + esc(run.status) + '"><span class="dot ' + esc(run.status) + '"></span>' + esc(run.status === 'waiting' ? 'Decision Needed' : run.status) + '</span></div>' +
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

  // ---- Interactive Terminal (xterm.js + WebSocket + node-pty) ----
  function toggleTerminalDock() {
    dockCollapsed = !dockCollapsed;
    const dock = document.getElementById('termDock');
    dock.classList.toggle('collapsed', dockCollapsed);
    document.getElementById('dockCollapseBtn').textContent = dockCollapsed ? 'Show' : 'Hide';
    if (!dockCollapsed) fitActiveTerm();
  }

  function fitActiveTerm() {
    if (!activeTermId || dockCollapsed) return;
    const entry = terms.get(activeTermId);
    if (!entry) return;
    try {
      entry.fit.fit();
      if (entry.ws && entry.ws.readyState === WebSocket.OPEN) {
        entry.ws.send(JSON.stringify({ type: 'resize', cols: entry.xterm.cols, rows: entry.xterm.rows }));
      }
      entry.xterm.focus();
    } catch {}
  }

  function renderTermTabs() {
    const tabsEl = document.getElementById('termTabs');
    const emptyEl = document.getElementById('termEmpty');
    const cwdEl = document.getElementById('termCwd');
    if (terms.size === 0) {
      tabsEl.innerHTML = '<span class="muted" style="font-size:12px;">Interactive Terminal</span>';
      if (emptyEl) emptyEl.style.display = 'flex';
      cwdEl.textContent = '';
      return;
    }
    if (emptyEl) emptyEl.style.display = 'none';
    tabsEl.innerHTML = Array.from(terms.values()).map(t =>
      '<button type="button" class="term-tab ' + (t.id === activeTermId ? 'active' : '') + '" onclick="selectTerm(\\'' + esc(t.id) + '\\')">' +
        '<span class="dot ' + (t.alive ? 'running' : 'failed') + '"></span>' +
        '<span>' + esc(t.label) + '</span>' +
        '<span class="term-tab-close" onclick="event.stopPropagation(); closeTerm(\\'' + esc(t.id) + '\\')">×</span>' +
      '</button>'
    ).join('');
    const active = terms.get(activeTermId);
    cwdEl.textContent = active ? active.cwd : '';
  }

  function selectTerm(id) {
    activeTermId = id;
    for (const t of terms.values()) {
      t.el.classList.toggle('active', t.id === id);
    }
    renderTermTabs();
    setTimeout(fitActiveTerm, 20);
  }

  async function closeTerm(id) {
    const t = terms.get(id);
    if (!t) return;
    try { t.ws && t.ws.close(); } catch {}
    try { t.xterm.dispose(); } catch {}
    t.el.remove();
    terms.delete(id);
    await fetch('/api/terminals?id=' + encodeURIComponent(id), { method: 'DELETE' });
    if (activeTermId === id) {
      const next = terms.keys().next().value || null;
      if (next) selectTerm(next);
      else { activeTermId = null; renderTermTabs(); }
    } else {
      renderTermTabs();
    }
  }

  function attachTerm(meta) {
    if (terms.has(meta.id)) {
      selectTerm(meta.id);
      return;
    }
    if (typeof Terminal === 'undefined') {
      alert('xterm.js failed to load. Check node_modules in Ai-SDLC.');
      return;
    }
    const stage = document.getElementById('termStage');
    const el = document.createElement('div');
    el.className = 'term-pane';
    stage.appendChild(el);

    const xterm = new Terminal({
      cursorBlink: true,
      fontSize: 12.5,
      fontFamily: 'ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace',
      theme: { background: '#0c0c0f', foreground: '#ededf0', cursor: '#5e9cff' },
      scrollback: 5000,
    });
    const fit = new FitAddon.FitAddon();
    xterm.loadAddon(fit);
    xterm.open(el);

    const wsProto = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const ws = new WebSocket(wsProto + '//' + location.host + '/ws/terminal?id=' + encodeURIComponent(meta.id));
    const entry = { ...meta, xterm, fit, el, ws };
    terms.set(meta.id, entry);

    xterm.onData(data => {
      if (ws.readyState === WebSocket.OPEN) {
        ws.send(JSON.stringify({ type: 'input', data }));
      }
    });
    ws.onopen = () => {
      fitActiveTerm();
    };
    ws.onmessage = (ev) => {
      try {
        const msg = JSON.parse(ev.data);
        if (msg.type === 'data') xterm.write(msg.data);
        else if (msg.type === 'exit') {
          entry.alive = false;
          xterm.write('\\r\\n\\x1b[33m[process exited with code ' + msg.exitCode + ']\\x1b[0m\\r\\n');
          renderTermTabs();
        }
      } catch {}
    };

    selectTerm(meta.id);
  }

  async function launchTerminal(tool) {
    if (dockCollapsed) toggleTerminalDock();
    const res = await fetch('/api/terminals', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ tool, run: selectedRun || null }),
    });
    const data = await res.json();
    if (!res.ok) {
      alert(data.error || 'Could not start terminal.');
      return;
    }
    attachTerm(data);
  }

  async function restoreTerminals() {
    try {
      const res = await fetch('/api/terminals');
      if (!res.ok) return;
      const list = await res.json();
      for (const meta of list) {
        if (meta.alive) attachTerm(meta);
      }
    } catch {}
  }

  // Drag resize for terminal dock
  (() => {
    const resizer = document.getElementById('termResizer');
    const dock = document.getElementById('termDock');
    let dragging = false;
    resizer.addEventListener('mousedown', () => { dragging = true; document.body.style.userSelect = 'none'; });
    window.addEventListener('mousemove', (e) => {
      if (!dragging) return;
      const h = Math.max(120, Math.min(window.innerHeight - 200, window.innerHeight - e.clientY));
      dock.style.height = h + 'px';
      fitActiveTerm();
    });
    window.addEventListener('mouseup', () => {
      if (!dragging) return;
      dragging = false;
      document.body.style.userSelect = '';
      fitActiveTerm();
    });
    window.addEventListener('resize', fitActiveTerm);
  })();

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
      if (r.status !== 'running' && r.status !== 'waiting') continue;
      const totalMs = r.steps.reduce((a, s) => a + stepElapsed(s), 0);
      const sideEl = document.querySelector('[data-run-timer="' + r.run + '"]');
      if (sideEl) sideEl.textContent = fmtDur(totalMs);
      if (r.run === selectedRun) {
        const totalEl = document.getElementById('totalTimer');
        if (totalEl) totalEl.textContent = fmtDur(totalMs);
        for (const s of r.steps) {
          if (s.status !== 'running' && s.status !== 'waiting') continue;
          const cell = document.querySelector('[data-step-timer="' + s.id + '"]');
          if (cell) cell.textContent = fmtDur(stepElapsed(s));
        }
      }
    }
  }, 1000);

  refresh();
  restoreTerminals();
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

  const server = http.createServer(async (req, res) => {
    const reqUrl = new URL(req.url || '/', 'http://127.0.0.1');

    if (reqUrl.pathname === '/' || reqUrl.pathname === '/index.html') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(renderDashboardHtml());
      return;
    }

    if (VENDOR_FILES[reqUrl.pathname]) {
      const f = VENDOR_FILES[reqUrl.pathname];
      if (!fs.existsSync(f)) {
        res.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
        res.end('Missing vendor asset; run npm install in Ai-SDLC');
        return;
      }
      const ext = path.extname(f).toLowerCase();
      res.writeHead(200, { 'Content-Type': MIME_TYPES[ext] || 'application/octet-stream' });
      fs.createReadStream(f).pipe(res);
      return;
    }

    if (reqUrl.pathname === '/api/runs') {
      const data = collectDashboardData(projectDir);
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(data));
      return;
    }

    if (reqUrl.pathname === '/api/decide' && req.method === 'POST') {
      try {
        const body = await readJsonBody(req);
        const runName = body.run;
        const stepId = body.stepId;
        const decision = typeof body.decision === 'string' ? body.decision.trim() : '';
        if (!isSafeName(runName) || !isSafeName(stepId) || !decision) {
          res.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' });
          res.end(JSON.stringify({ error: 'Invalid run, stepId, or decision' }));
          return;
        }
        const evPath = path.join(aiDir, 'runs', runName, 'events.jsonl');
        if (!fs.existsSync(evPath)) {
          res.writeHead(404, { 'Content-Type': 'application/json; charset=utf-8' });
          res.end(JSON.stringify({ error: 'Run not found' }));
          return;
        }
        const events = parseEvents(evPath);
        let round = 1;
        for (const e of events) {
          if (e.stepId === stepId && e.round) round = e.round;
        }
        const record = {
          ts: new Date().toISOString(),
          type: 'step.decision',
          stepId,
          round,
          decision,
          by: 'dashboard',
        };
        fs.appendFileSync(evPath, JSON.stringify(record) + '\n', 'utf8');

        let sentToTerminal = false;
        if (body.sendToTerminal) {
          let target = body.terminalId ? ptySessions.get(body.terminalId) : null;
          if (!target || !target.alive) {
            target = Array.from(ptySessions.values()).find((s) => s.alive && s.run === runName)
              || Array.from(ptySessions.values()).find((s) => s.alive);
          }
          if (target && target.alive) {
            target.term.write(decision + '\r');
            sentToTerminal = true;
          }
        }

        res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ ok: true, decision, sentToTerminal }));
      } catch (err) {
        res.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ error: err.message }));
      }
      return;
    }

    if (reqUrl.pathname === '/api/terminals' && req.method === 'GET') {
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' });
      res.end(JSON.stringify(Array.from(ptySessions.values()).map(serializeTerm)));
      return;
    }

    if (reqUrl.pathname === '/api/terminals' && req.method === 'POST') {
      try {
        const body = await readJsonBody(req);
        const session = createTerminalSession(projectDir, aiDir, body);
        res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify(serializeTerm(session)));
      } catch (err) {
        res.writeHead(500, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ error: err.message }));
      }
      return;
    }

    if (reqUrl.pathname === '/api/terminals' && req.method === 'DELETE') {
      const id = reqUrl.searchParams.get('id') || '';
      const session = ptySessions.get(id);
      if (session) {
        try { session.term.kill(); } catch { }
        ptySessions.delete(id);
      }
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ ok: true }));
      return;
    }

    if (reqUrl.pathname === '/api/artifact') {
      const rel = reqUrl.searchParams.get('path') || '';
      const runName = reqUrl.searchParams.get('run') || '';
      const resolved = resolveArtifactFile(projectDir, aiDir, rel, runName);
      if (!resolved) {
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

  server.on('upgrade', (req, socket) => {
    const reqUrl = new URL(req.url || '/', 'http://127.0.0.1');
    if (reqUrl.pathname !== '/ws/terminal') {
      socket.destroy();
      return;
    }
    const id = reqUrl.searchParams.get('id') || '';
    const session = ptySessions.get(id);
    const key = req.headers['sec-websocket-key'];
    if (!session || !key) {
      socket.destroy();
      return;
    }
    const accept = crypto
      .createHash('sha1')
      .update(`${key}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`)
      .digest('base64');

    socket.write([
      'HTTP/1.1 101 Switching Protocols',
      'Upgrade: websocket',
      'Connection: Upgrade',
      `Sec-WebSocket-Accept: ${accept}`,
      '',
      '',
    ].join('\r\n'));

    session.clients.add(socket);
    if (session.scrollback) {
      sendWsJson(socket, { type: 'data', data: session.scrollback });
    }
    if (!session.alive) {
      sendWsJson(socket, { type: 'exit', exitCode: session.exitCode });
    }

    attachWsDecoder(
      socket,
      (raw) => {
        try {
          const msg = JSON.parse(raw);
          if (msg.type === 'input' && typeof msg.data === 'string' && session.alive) {
            session.term.write(msg.data);
          } else if (msg.type === 'resize' && Number.isInteger(msg.cols) && Number.isInteger(msg.rows) && session.alive) {
            session.term.resize(Math.max(10, msg.cols), Math.max(4, msg.rows));
          }
        } catch {
          // Ignore malformed control packet.
        }
      },
      () => {
        session.clients.delete(socket);
      },
    );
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
