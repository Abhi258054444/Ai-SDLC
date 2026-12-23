#!/usr/bin/env node
// Stateless workflow step tracker for Ai-SDLC (inspired by yok's init/next/done model).
// Zero external dependencies; uses append-only JSONL events in <project>/.ai-sdlc/runs/<name>/events.jsonl.
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { execSync, spawn, spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const PLUGIN_ROOT = path.resolve(HERE, '..');
const BUILTIN_WORKFLOWS_DIR = path.join(PLUGIN_ROOT, 'workflows');
const MAX_REJECTIONS = 3;

function fail(message, extra = undefined) {
  if (extra) {
    process.stderr.write(JSON.stringify({ ok: false, error: message, ...extra }, null, 2) + '\n');
  } else {
    process.stderr.write(message + '\n');
  }
  process.exit(1);
}

function printJson(value) {
  process.stdout.write(JSON.stringify(value, null, 2) + '\n');
}

function parseArgs(argv) {
  const positionals = [];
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
    } else {
      positionals.push(token);
    }
  }
  return { positionals, flags };
}

function resolveProjectDir(flagValue) {
  if (flagValue && typeof flagValue === 'string') {
    return path.resolve(flagValue);
  }
  try {
    return execSync('git rev-parse --show-toplevel', { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch {
    return process.cwd();
  }
}

function projectWorkflowsDir(projectDir) {
  return path.join(projectDir, '.ai-sdlc', 'workflows');
}

function runsRootDir(projectDir) {
  return path.join(projectDir, '.ai-sdlc', 'runs');
}

function runDir(projectDir, runName) {
  return path.join(runsRootDir(projectDir), runName);
}

function worktreeDir(projectDir, runName) {
  return path.join(projectDir, '.ai-sdlc', 'worktrees', runName);
}

function eventsFile(projectDir, runName) {
  return path.join(runDir(projectDir, runName), 'events.jsonl');
}

function effectiveWorkDir(projectDir, state) {
  return state && state.worktreePath ? state.worktreePath : projectDir;
}

function loadProjectConfig(projectDir) {
  const cfgPath = path.join(projectDir, '.ai-sdlc', 'config.json');
  if (!fs.existsSync(cfgPath)) return {};
  try {
    const parsed = JSON.parse(fs.readFileSync(cfgPath, 'utf8'));
    return parsed && typeof parsed === 'object' && !Array.isArray(parsed) ? parsed : {};
  } catch {
    return {};
  }
}

function isSafeName(name) {
  return typeof name === 'string' && /^[a-zA-Z0-9][a-zA-Z0-9._-]*$/.test(name);
}

function listWorkflowFiles(dir, source) {
  if (!fs.existsSync(dir)) return [];
  const entries = fs.readdirSync(dir, { withFileTypes: true });
  const results = [];
  for (const entry of entries) {
    if (!entry.isFile() || !entry.name.endsWith('.json')) continue;
    const fullPath = path.join(dir, entry.name);
    let parsed = null;
    try {
      parsed = JSON.parse(fs.readFileSync(fullPath, 'utf8'));
    } catch {
      // Surface invalid files in verify; keep listing resilient.
    }
    results.push({
      name: parsed && typeof parsed.name === 'string' ? parsed.name : entry.name.replace(/\.json$/, ''),
      description: parsed && typeof parsed.description === 'string' ? parsed.description : '(invalid JSON)',
      source,
      path: fullPath,
    });
  }
  return results;
}

function resolveWorkflowPath(nameOrPath, projectDir) {
  if (!nameOrPath) fail('Missing workflow name or file path.');
  const candidate = path.resolve(projectDir, nameOrPath);
  if (fs.existsSync(candidate) && fs.statSync(candidate).isFile()) {
    return candidate;
  }
  const cleanName = nameOrPath.replace(/\.json$/, '');
  const projCandidate = path.join(projectWorkflowsDir(projectDir), `${cleanName}.json`);
  if (fs.existsSync(projCandidate)) return projCandidate;
  const builtinCandidate = path.join(BUILTIN_WORKFLOWS_DIR, `${cleanName}.json`);
  if (fs.existsSync(builtinCandidate)) return builtinCandidate;
  fail(`Workflow "${nameOrPath}" not found in ${projectWorkflowsDir(projectDir)} or ${BUILTIN_WORKFLOWS_DIR}.`);
}

function loadAndValidateWorkflow(filePath) {
  let raw;
  try {
    raw = fs.readFileSync(filePath, 'utf8');
  } catch (err) {
    return { valid: false, errors: [`Cannot read ${filePath}: ${err.message}`], workflow: null };
  }
  let wf;
  try {
    wf = JSON.parse(raw);
  } catch (err) {
    return { valid: false, errors: [`Invalid JSON in ${filePath}: ${err.message}`], workflow: null };
  }

  const errors = [];
  if (!wf || typeof wf !== 'object' || Array.isArray(wf)) {
    errors.push('Workflow root must be a JSON object.');
    return { valid: false, errors, workflow: null };
  }
  if (!isSafeName(wf.name)) errors.push('`name` is required and must use letters, numbers, ".", "_", or "-".');
  if (typeof wf.description !== 'string' || !wf.description.trim()) errors.push('`description` must be a non-empty string.');
  if (!Array.isArray(wf.steps) || wf.steps.length === 0) {
    errors.push('`steps` must be a non-empty array.');
    return { valid: false, errors, workflow: null };
  }

  const seenIds = new Set();
  for (let i = 0; i < wf.steps.length; i += 1) {
    const step = wf.steps[i];
    const label = `steps[${i}]`;
    if (!step || typeof step !== 'object' || Array.isArray(step)) {
      errors.push(`${label} must be an object.`);
      continue;
    }
    if (!isSafeName(step.id)) {
      errors.push(`${label}.id is required and must use letters, numbers, ".", "_", or "-".`);
    } else if (seenIds.has(step.id)) {
      errors.push(`Duplicate step id: "${step.id}".`);
    } else {
      seenIds.add(step.id);
    }
    if (typeof step.title !== 'string' || !step.title.trim()) errors.push(`${label}.title must be a non-empty string.`);
    if (typeof step.instructions !== 'string' || !step.instructions.trim()) {
      errors.push(`${label}.instructions must be a non-empty string.`);
    }
    if (step.type !== undefined && step.type !== 'step' && step.type !== 'compact') {
      errors.push(`${label}.type must be "step" or "compact".`);
    }
    if (step.keep !== undefined && (!Array.isArray(step.keep) || step.keep.some((k) => typeof k !== 'string'))) {
      errors.push(`${label}.keep must be an array of strings.`);
    }
    if (step.requireFiles !== undefined && (!Array.isArray(step.requireFiles) || step.requireFiles.some((f) => typeof f !== 'string'))) {
      errors.push(`${label}.requireFiles must be an array of file paths.`);
    }
    if (step.verifyCmd !== undefined && typeof step.verifyCmd !== 'string') {
      errors.push(`${label}.verifyCmd must be a string.`);
    }
    if (step.dependsOn !== undefined && (!Array.isArray(step.dependsOn) || step.dependsOn.some((d) => typeof d !== 'string'))) {
      errors.push(`${label}.dependsOn must be an array of step ids.`);
    }
    if (step.maxRounds !== undefined && (!Number.isInteger(step.maxRounds) || step.maxRounds < 1)) {
      errors.push(`${label}.maxRounds must be a positive integer.`);
    }
    if (step.allowFailure !== undefined && typeof step.allowFailure !== 'boolean') {
      errors.push(`${label}.allowFailure must be a boolean.`);
    }
  }

  for (const step of wf.steps) {
    if (!Array.isArray(step.dependsOn)) continue;
    for (const dep of step.dependsOn) {
      if (!seenIds.has(dep)) {
        errors.push(`Step "${step.id}" dependsOn unknown step "${dep}".`);
      } else if (dep === step.id) {
        errors.push(`Step "${step.id}" cannot depend on itself.`);
      }
    }
  }

  return { valid: errors.length === 0, errors, workflow: wf };
}

function appendEvent(projectDir, runName, event) {
  const file = eventsFile(projectDir, runName);
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const record = { ts: new Date().toISOString(), ...event };
  fs.appendFileSync(file, JSON.stringify(record) + '\n', 'utf8');
  return record;
}

function readEvents(projectDir, runName) {
  const file = eventsFile(projectDir, runName);
  if (!fs.existsSync(file)) fail(`Run "${runName}" not found (${file}).`);
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/).filter((l) => l.trim());
  return lines.map((line, index) => {
    try {
      return JSON.parse(line);
    } catch {
      fail(`Corrupt event at ${file}:${index + 1}`);
    }
  });
}

function expandTemplate(text, vars) {
  if (typeof text !== 'string') return text;
  return text.replace(/\{([a-zA-Z0-9_]+)\}/g, (match, key) => (vars[key] !== undefined ? String(vars[key]) : match));
}

function foldState(events) {
  const state = {
    run: null,
    workflowPath: null,
    workflowName: null,
    vars: {},
    worktreePath: null,
    branch: null,
    baseBranch: null,
    tmuxSession: null,
    cliTool: null,
    steps: {},
    activeStepId: null,
  };
  for (const ev of events) {
    if (ev.type === 'run.started') {
      state.run = ev.run;
      state.workflowPath = ev.workflowPath;
      state.workflowName = ev.workflowName;
      state.vars = ev.vars || {};
      state.worktreePath = ev.worktreePath || null;
      state.branch = ev.branch || null;
      state.baseBranch = ev.baseBranch || null;
      state.tmuxSession = ev.tmuxSession || null;
      state.cliTool = ev.cliTool || null;
    } else if (ev.type === 'worktree.removed') {
      state.worktreePath = null;
    } else if (ev.type === 'step.started') {
      const prev = state.steps[ev.stepId] || { rounds: 0, rejections: 0, history: [] };
      state.steps[ev.stepId] = {
        ...prev,
        status: 'active',
        round: ev.round,
        rounds: Math.max(prev.rounds, ev.round),
        waiting: null,
      };
      state.activeStepId = ev.stepId;
    } else if (ev.type === 'step.waiting') {
      const prev = state.steps[ev.stepId] || { rounds: 1, rejections: 0, history: [] };
      state.steps[ev.stepId] = {
        ...prev,
        status: 'active',
        waiting: {
          question: ev.question || 'Decision needed',
          options: Array.isArray(ev.options) ? ev.options : [],
          artifact: ev.artifact || null,
          since: ev.ts || null,
        },
      };
    } else if (ev.type === 'step.decision') {
      const prev = state.steps[ev.stepId] || { rounds: 1, rejections: 0, history: [] };
      state.steps[ev.stepId] = {
        ...prev,
        waiting: null,
        lastDecision: {
          decision: ev.decision || '',
          by: ev.by || 'user',
          ts: ev.ts || null,
        },
      };
    } else if (ev.type === 'step.rejected') {
      const s = state.steps[ev.stepId];
      if (s) {
        s.rejections += 1;
        s.lastError = ev.reason || 'Rejected';
      }
    } else if (ev.type === 'step.completed') {
      const prev = state.steps[ev.stepId] || { rounds: ev.round || 1, rejections: 0, history: [] };
      state.steps[ev.stepId] = {
        ...prev,
        status: 'passed',
        round: ev.round || prev.round || 1,
        summary: ev.summary || '',
        rejections: 0,
        waiting: null,
        history: [...prev.history, { round: ev.round || 1, status: 'pass', summary: ev.summary || '' }],
      };
      if (state.activeStepId === ev.stepId) state.activeStepId = null;
    } else if (ev.type === 'step.failed') {
      const prev = state.steps[ev.stepId] || { rounds: ev.round || 1, rejections: 0, history: [] };
      state.steps[ev.stepId] = {
        ...prev,
        status: 'failed',
        round: ev.round || prev.round || 1,
        summary: ev.summary || '',
        waiting: null,
        history: [...prev.history, { round: ev.round || 1, status: 'fail', summary: ev.summary || '' }],
      };
      if (state.activeStepId === ev.stepId) state.activeStepId = null;
    }
  }
  return state;
}

function cmdList(flags) {
  const projectDir = resolveProjectDir(flags.project);
  const builtins = listWorkflowFiles(BUILTIN_WORKFLOWS_DIR, 'built-in');
  const customs = listWorkflowFiles(projectWorkflowsDir(projectDir), 'project');
  // Project workflows with the same name override built-ins.
  const byName = new Map();
  for (const wf of builtins) byName.set(wf.name, wf);
  for (const wf of customs) byName.set(wf.name, wf);
  printJson({ workflows: Array.from(byName.values()) });
}

function cmdVerify(positionals, flags) {
  const projectDir = resolveProjectDir(flags.project);
  const target = positionals[0];
  const filePath = resolveWorkflowPath(target, projectDir);
  const result = loadAndValidateWorkflow(filePath);
  if (!result.valid) {
    fail(`Workflow validation failed for ${filePath}`, { errors: result.errors });
  }
  printJson({ ok: true, name: result.workflow.name, steps: result.workflow.steps.length, path: filePath });
}

function shellQuote(value) {
  return `'${String(value).replace(/'/g, `'\\''`)}'`;
}

function hasTmux() {
  const res = spawnSync('tmux', ['-V'], { stdio: 'ignore' });
  return !res.error && res.status === 0;
}

function tmuxSessionName(runName) {
  return `ai-sdlc-${String(runName).replace(/[^a-zA-Z0-9_-]/g, '-')}`;
}

function tmuxHasSession(sessionName) {
  if (!sessionName || !hasTmux()) return false;
  const res = spawnSync('tmux', ['has-session', '-t', sessionName], { stdio: 'ignore' });
  return !res.error && res.status === 0;
}

function openBrowser(url) {
  const cmd = process.platform === 'darwin' ? 'open' : process.platform === 'win32' ? 'start' : 'xdg-open';
  try {
    spawn(cmd, [url], { detached: true, stdio: 'ignore' }).unref();
  } catch {
    // Non-fatal; URL is printed to stdout.
  }
}

async function waitForDashboard(port, timeoutMs = 4000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await isDashboardRunning(port)) return true;
    await new Promise((r) => setTimeout(r, 150));
  }
  return false;
}

function isDashboardRunning(port) {
  return new Promise((resolve) => {
    const req = http.get({ host: '127.0.0.1', port, path: '/api/runs', timeout: 250 }, (res) => {
      res.resume();
      resolve(res.statusCode >= 200 && res.statusCode < 500);
    });
    req.on('error', () => resolve(false));
    req.on('timeout', () => {
      req.destroy();
      resolve(false);
    });
  });
}

async function maybeStartDashboard(projectDir, config, flags, runName = null) {
  if (flags['no-dashboard'] || process.env.AI_SDLC_NO_DASHBOARD === '1' || config.autoOpenDashboard === false) {
    return null;
  }
  const dashboardScript = path.join(HERE, 'dashboard.mjs');
  if (!fs.existsSync(dashboardScript)) return null;
  const rawPort = flags.port !== undefined ? Number(flags.port) : Number(config.dashboardPort || 4321);
  const port = Number.isInteger(rawPort) && rawPort > 0 && rawPort < 65536 ? rawPort : 4321;
  const baseUrl = `http://127.0.0.1:${port}`;
  const targetUrl = runName ? `${baseUrl}/?run=${encodeURIComponent(runName)}` : baseUrl;
  const alreadyUp = await isDashboardRunning(port);
  if (!alreadyUp) {
    try {
      spawn(process.execPath, [dashboardScript, '--port', String(port), '--project', projectDir], {
        detached: true,
        stdio: 'ignore',
      }).unref();
      await waitForDashboard(port, 4000);
    } catch {
      return null;
    }
  }
  openBrowser(targetUrl);
  return targetUrl;
}

async function cmdInit(positionals, flags) {
  const projectDir = resolveProjectDir(flags.project);
  const config = loadProjectConfig(projectDir);
  const target = positionals[0] || config.defaultWorkflow || 'full-feature';
  const runName = flags.name;
  if (!isSafeName(runName)) {
    fail('Provide a valid --name <run-name> (letters, numbers, ".", "_", or "-").');
  }
  const filePath = resolveWorkflowPath(target, projectDir);
  const check = loadAndValidateWorkflow(filePath);
  if (!check.valid) fail(`Workflow validation failed for ${filePath}`, { errors: check.errors });

  const file = eventsFile(projectDir, runName);
  if (fs.existsSync(file)) fail(`Run "${runName}" already exists (${file}). Pick a new --name or use next/status.`);

  const vars = {
    run: runName,
    feature: typeof flags.feature === 'string' && flags.feature.trim() ? flags.feature.trim() : runName,
  };

  const wantWorktree = flags['no-worktree']
    ? false
    : flags.worktree !== undefined
      ? Boolean(flags.worktree)
      : Boolean(config.useWorktree);

  let worktreePath = null;
  let branch = null;
  let baseBranch = typeof config.baseBranch === 'string' && config.baseBranch.trim() ? config.baseBranch.trim() : null;
  if (!baseBranch) {
    try {
      baseBranch = execSync('git rev-parse --abbrev-ref HEAD', { cwd: projectDir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
    } catch {
      baseBranch = null;
    }
  }
  if (wantWorktree) {
    if (typeof flags.base === 'string' && flags.base.trim()) {
      baseBranch = flags.base.trim();
    }
    if (!baseBranch) {
      fail('Cannot determine base branch for --worktree. Set baseBranch in .ai-sdlc/config.json or pass --base <branch>.');
    }
    const prefix = typeof config.branchPrefix === 'string' ? config.branchPrefix : 'feature/';
    branch = typeof flags.branch === 'string' && flags.branch.trim()
      ? flags.branch.trim()
      : `${prefix}${vars.feature}`;
    worktreePath = worktreeDir(projectDir, runName);
    if (fs.existsSync(worktreePath)) {
      fail(`Worktree path already exists: ${worktreePath}`);
    }
    fs.mkdirSync(path.dirname(worktreePath), { recursive: true });
    try {
      execSync(`git worktree add -b ${JSON.stringify(branch)} ${JSON.stringify(worktreePath)} ${JSON.stringify(baseBranch)}`, {
        cwd: projectDir,
        stdio: 'pipe',
        encoding: 'utf8',
      });
    } catch (err) {
      fail(`Failed to create worktree: ${(err.stderr || err.message || '').toString().trim()}`);
    }
  } else {
    try {
      branch = execSync('git rev-parse --abbrev-ref HEAD', { cwd: projectDir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
    } catch {
      branch = null;
    }
  }

  let requestFile = null;
  const promptText = typeof flags.prompt === 'string' && flags.prompt.trim() ? flags.prompt.trim() : null;
  const promptFileFlag = typeof flags['prompt-file'] === 'string' && flags['prompt-file'].trim() ? flags['prompt-file'].trim() : null;
  if (promptText || promptFileFlag) {
    let content = promptText || '';
    if (promptFileFlag) {
      const resolvedPromptPath = path.resolve(projectDir, promptFileFlag);
      if (!fs.existsSync(resolvedPromptPath)) {
        fail(`Prompt file not found: ${resolvedPromptPath}`);
      }
      content = fs.readFileSync(resolvedPromptPath, 'utf8').trim();
    }
    if (content) {
      const targetRoot = worktreePath || projectDir;
      const reqRel = path.posix.join('.ai-sdlc', 'runs', runName, 'request.md');
      const reqAbs = path.join(targetRoot, reqRel);
      fs.mkdirSync(path.dirname(reqAbs), { recursive: true });
      fs.writeFileSync(reqAbs, content + '\n', 'utf8');
      requestFile = reqRel;
    }
  }

  const cliTool = typeof flags.cli === 'string' && flags.cli.trim() ? flags.cli.trim().toLowerCase() : null;
  if (cliTool && !['codex', 'claude', 'opencode'].includes(cliTool)) {
    fail(`Unsupported --cli "${cliTool}". Use codex, claude, or opencode.`);
  }

  const targetDir = worktreePath || projectDir;
  const reqHint = requestFile
    ? ` Read requirements from ${requestFile}.`
    : '';
  const skillPrefix = cliTool === 'claude' ? '/ai-sdlc:sdlc-lifecycle' : 'sdlc-lifecycle';
  const kickoffPrompt = `${skillPrefix} Continue started run --run ${runName} (worktree already created; do NOT call ai-sdlc start again).${reqHint}`;

  let tmuxSession = null;
  if (cliTool && hasTmux()) {
    const candidate = tmuxSessionName(runName);
    if (tmuxHasSession(candidate)) {
      fail(`tmux session "${candidate}" already exists. Attach with "ai-sdlc attach --run ${runName}" or pick a new --name.`);
    }
    const cliArgs = cliTool === 'opencode' ? ['--prompt', kickoffPrompt] : [kickoffPrompt];
    const shellCmd = [cliTool, ...cliArgs].map(shellQuote).join(' ');
    const createRes = spawnSync('tmux', ['new-session', '-d', '-s', candidate, '-c', targetDir, shellCmd], {
      encoding: 'utf8',
      stdio: 'pipe',
    });
    if (createRes.error || createRes.status !== 0) {
      fail(`Failed to start tmux session "${candidate}": ${(createRes.stderr || createRes.error?.message || '').toString().trim()}`);
    }
    spawnSync('tmux', ['set-option', '-t', candidate, 'mouse', 'on'], { stdio: 'ignore' });
    tmuxSession = candidate;
  }

  appendEvent(projectDir, runName, {
    type: 'run.started',
    run: runName,
    workflowName: check.workflow.name,
    workflowPath: filePath,
    vars,
    worktreePath,
    branch,
    baseBranch,
    ...(requestFile ? { requestFile } : {}),
    ...(cliTool ? { cliTool } : {}),
    ...(tmuxSession ? { tmuxSession } : {}),
  });

  const dashboardUrl = await maybeStartDashboard(projectDir, config, flags, runName);

  printJson({
    ok: true,
    run: runName,
    workflow: check.workflow.name,
    eventsFile: file,
    ...(worktreePath ? { worktreePath, branch, baseBranch } : {}),
    ...(requestFile ? { requestFile } : {}),
    ...(dashboardUrl ? { dashboardUrl } : {}),
    ...(cliTool ? { cli: cliTool, kickoffPrompt } : {}),
    ...(tmuxSession ? { tmuxSession, attachCmd: `ai-sdlc attach --run ${runName}` } : {}),
    totalSteps: check.workflow.steps.length,
    nextCmd: `ai-sdlc next --run ${runName}`,
  });

  if (cliTool && !tmuxSession) {
    process.stderr.write(`Note: tmux not found; running "${cliTool}" in this terminal instead.\n`);
    const args = cliTool === 'opencode' ? ['--prompt', kickoffPrompt] : [kickoffPrompt];
    const res = spawnSync(cliTool, args, { cwd: targetDir, stdio: 'inherit' });
    if (res.error) {
      fail(`Failed to launch "${cliTool}": ${res.error.message}`);
    }
    if (typeof res.status === 'number' && res.status !== 0) {
      process.exit(res.status);
    }
  }
}

function pickNextStep(workflow, state) {
  for (const step of workflow.steps) {
    const info = state.steps[step.id];
    const maxRounds = step.maxRounds || 1;

    if (info && info.status === 'active') {
      return { kind: 'step', step, round: info.round || 1, resumed: true };
    }
    if (info && info.status === 'passed') {
      continue;
    }
    if (info && info.status === 'failed') {
      if ((info.round || 1) < maxRounds) {
        return { kind: 'step', step, round: (info.round || 1) + 1, retryAfterFail: true };
      }
      if (step.allowFailure) {
        continue;
      }
      return {
        kind: 'blocked',
        stepId: step.id,
        reason: `Step "${step.id}" failed after ${info.round || 1}/${maxRounds} round(s): ${info.summary || 'no details'}.`,
      };
    }

    const deps = Array.isArray(step.dependsOn) ? step.dependsOn : [];
    const depsSatisfied = deps.every((depId) => {
      const depInfo = state.steps[depId];
      const depDef = workflow.steps.find((s) => s.id === depId);
      if (!depInfo) return false;
      if (depInfo.status === 'passed') return true;
      if (depInfo.status === 'failed' && depDef && depDef.allowFailure) return true;
      return false;
    });
    if (depsSatisfied) {
      return { kind: 'step', step, round: 1, resumed: false };
    }
  }
  return { kind: 'finished' };
}

function cmdNext(flags) {
  const projectDir = resolveProjectDir(flags.project);
  const runName = flags.run;
  if (!isSafeName(runName)) fail('Provide --run <run-name>.');
  const events = readEvents(projectDir, runName);
  const state = foldState(events);
  const check = loadAndValidateWorkflow(state.workflowPath);
  if (!check.valid) fail(`Workflow changed or invalid: ${state.workflowPath}`, { errors: check.errors });

  const pick = pickNextStep(check.workflow, state);
  if (pick.kind === 'finished') {
    printJson({
      kind: 'finished',
      run: runName,
      workflow: check.workflow.name,
      completedSteps: check.workflow.steps.map((s) => s.id),
    });
    return;
  }
  if (pick.kind === 'blocked') {
    printJson({
      kind: 'blocked',
      run: runName,
      workflow: check.workflow.name,
      stepId: pick.stepId,
      reason: pick.reason,
    });
    return;
  }

  const { step, round, resumed } = pick;
  if (!resumed) {
    appendEvent(projectDir, runName, { type: 'step.started', stepId: step.id, round });
  }

  const requireFiles = (step.requireFiles || []).map((f) => expandTemplate(f, state.vars));
  const verifyCmd = step.verifyCmd ? expandTemplate(step.verifyCmd, state.vars) : null;
  const selfRel = path.relative(projectDir, fileURLToPath(import.meta.url));
  const stepState = state.steps[step.id];
  printJson({
    kind: step.type === 'compact' ? 'compact' : 'step',
    run: runName,
    workflow: check.workflow.name,
    stepId: step.id,
    title: step.title,
    round,
    maxRounds: step.maxRounds || 1,
    resumed: Boolean(resumed),
    instructions: expandTemplate(step.instructions, state.vars),
    ...(Array.isArray(step.keep) && step.keep.length > 0 ? { keep: step.keep.map((k) => expandTemplate(k, state.vars)) } : {}),
    ...(state.worktreePath ? { worktreePath: state.worktreePath, branch: state.branch, baseBranch: state.baseBranch } : {}),
    ...(stepState && stepState.waiting ? { waiting: stepState.waiting } : {}),
    ...(stepState && stepState.lastDecision ? { lastDecision: stepState.lastDecision } : {}),
    requireFiles,
    verifyCmd,
    doneCmd: `node ${selfRel} done ${step.id} --run ${runName} --summary "<one-line summary>"`,
  });
}

async function cmdWait(positionals, flags) {
  const projectDir = resolveProjectDir(flags.project);
  const stepId = positionals[0];
  const runName = flags.run;
  const question = typeof flags.question === 'string' && flags.question.trim()
    ? flags.question.trim()
    : 'Waiting for user decision';
  const options = typeof flags.options === 'string' && flags.options.trim()
    ? flags.options.split(',').map((s) => s.trim()).filter(Boolean)
    : ['Approve', 'Request changes'];
  const artifact = typeof flags.artifact === 'string' && flags.artifact.trim() ? flags.artifact.trim() : null;

  if (!isSafeName(stepId)) fail('Usage: wait <step-id> --run <run-name> --question "..." [--options "A,B"] [--artifact "..."] [--block]');
  if (!isSafeName(runName)) fail('Provide --run <run-name>.');

  const events = readEvents(projectDir, runName);
  const state = foldState(events);
  const info = state.steps[stepId];
  if (!info || info.status !== 'active') {
    fail(`Cannot mark "${stepId}" waiting: it is not the active step.`, { activeStepId: state.activeStepId });
  }
  const round = info.round || 1;
  appendEvent(projectDir, runName, {
    type: 'step.waiting',
    stepId,
    round,
    question,
    options,
    artifact,
  });

  if (!flags.block) {
    printJson({ ok: true, run: runName, stepId, round, waiting: true, question, options, artifact });
    return;
  }

  // Block until a step.decision event is appended (e.g. from the dashboard or `ai-sdlc decide`).
  const startLen = events.length + 1;
  while (true) {
    await new Promise((r) => setTimeout(r, 500));
    const latest = readEvents(projectDir, runName);
    for (let i = startLen; i < latest.length; i += 1) {
      const ev = latest[i];
      if (ev.type === 'step.decision' && ev.stepId === stepId) {
        printJson({ ok: true, run: runName, stepId, decision: ev.decision, by: ev.by || 'dashboard', ts: ev.ts });
        return;
      }
    }
  }
}

function cmdDecide(positionals, flags) {
  const projectDir = resolveProjectDir(flags.project);
  const stepId = positionals[0];
  const runName = flags.run;
  const decision = typeof flags.decision === 'string' ? flags.decision.trim() : '';
  const by = typeof flags.by === 'string' && flags.by.trim() ? flags.by.trim() : 'user';

  if (!isSafeName(stepId)) fail('Usage: decide <step-id> --run <run-name> --decision "..."');
  if (!isSafeName(runName)) fail('Provide --run <run-name>.');
  if (!decision) fail('Provide --decision "<choice or reply>".');

  const events = readEvents(projectDir, runName);
  const state = foldState(events);
  const info = state.steps[stepId];
  if (!info || info.status !== 'active') {
    fail(`Cannot record decision for "${stepId}": it is not the active step.`, { activeStepId: state.activeStepId });
  }
  const round = info.round || 1;
  const ev = appendEvent(projectDir, runName, {
    type: 'step.decision',
    stepId,
    round,
    decision,
    by,
  });
  printJson({ ok: true, run: runName, stepId, round, decision, by, ts: ev.ts });
}

function cmdDone(positionals, flags) {
  const projectDir = resolveProjectDir(flags.project);
  const stepId = positionals[0];
  const runName = flags.run;
  const status = flags.status || 'pass';
  const summary = typeof flags.summary === 'string' ? flags.summary : '';

  if (!isSafeName(stepId)) fail('Usage: done <step-id> --run <run-name> [--status pass|fail] [--summary "..."]');
  if (!isSafeName(runName)) fail('Provide --run <run-name>.');
  if (status !== 'pass' && status !== 'fail') fail('--status must be "pass" or "fail".');

  const events = readEvents(projectDir, runName);
  const state = foldState(events);
  const check = loadAndValidateWorkflow(state.workflowPath);
  if (!check.valid) fail(`Workflow changed or invalid: ${state.workflowPath}`, { errors: check.errors });

  const step = check.workflow.steps.find((s) => s.id === stepId);
  if (!step) fail(`Unknown step "${stepId}" in workflow "${check.workflow.name}".`);

  const info = state.steps[stepId];
  if (!info || info.status !== 'active') {
    fail(
      `Cannot complete "${stepId}": it is not the active step. Call "next --run ${runName}" first.`,
      { retryable: true, activeStepId: state.activeStepId },
    );
  }

  const workDir = effectiveWorkDir(projectDir, state);
  const round = info.round || 1;
  if (status === 'pass') {
    const missingFiles = [];
    for (const rawFile of step.requireFiles || []) {
      const rel = expandTemplate(rawFile, state.vars);
      const abs = path.resolve(workDir, rel);
      if (!fs.existsSync(abs)) {
        missingFiles.push(rel);
      }
    }

    let verifyError = null;
    if (missingFiles.length === 0 && step.verifyCmd) {
      const cmd = expandTemplate(step.verifyCmd, state.vars);
      try {
        execSync(cmd, { cwd: workDir, stdio: 'pipe', encoding: 'utf8' });
      } catch (err) {
        verifyError = (err.stderr || err.stdout || err.message || 'Verification command failed').toString().trim().slice(0, 600);
      }
    }

    if (missingFiles.length > 0 || verifyError) {
      const reason = missingFiles.length > 0
        ? `Missing required file(s): ${missingFiles.join(', ')}`
        : `Verify command failed: ${verifyError}`;
      appendEvent(projectDir, runName, { type: 'step.rejected', stepId, round, reason });
      const rejections = (info.rejections || 0) + 1;
      if (rejections >= MAX_REJECTIONS) {
        appendEvent(projectDir, runName, { type: 'step.failed', stepId, round, summary: `Rejected ${rejections} times: ${reason}` });
        fail(reason, { retryable: false, rejections, stepFailed: true });
      }
      fail(reason, { retryable: true, rejections, missingFiles, verifyError });
    }

    const completedEv = appendEvent(projectDir, runName, { type: 'step.completed', stepId, round, summary });
    if (step.type === 'compact') {
      const nextState = foldState([...events, completedEv]);
      const nextPick = pickNextStep(check.workflow, nextState);
      const nextStepId = nextPick && nextPick.kind === 'step' ? nextPick.step.id : null;
      const handoffFile = Array.isArray(step.requireFiles) && step.requireFiles[0]
        ? expandTemplate(step.requireFiles[0], state.vars)
        : null;
      const skillPrefix = state.cliTool === 'claude' ? '/ai-sdlc:sdlc-lifecycle' : 'sdlc-lifecycle';
      const resumePrompt = nextStepId && handoffFile
        ? `${skillPrefix} Resume run --run ${runName} from ${nextStepId} reading ONLY ${handoffFile}.`
        : null;
      printJson({
        ok: true,
        run: runName,
        stepId,
        status: 'pass',
        round,
        phaseBoundary: true,
        handoffFile,
        nextStepId,
        resumePrompt,
      });
      return;
    }
    printJson({ ok: true, run: runName, stepId, status: 'pass', round });
    return;
  }

  appendEvent(projectDir, runName, { type: 'step.failed', stepId, round, summary });
  const maxRounds = step.maxRounds || 1;
  printJson({
    ok: true,
    run: runName,
    stepId,
    status: 'fail',
    round,
    maxRounds,
    willRetry: round < maxRounds,
  });
}

function cmdStatus(flags) {
  const projectDir = resolveProjectDir(flags.project);
  const runName = flags.run;
  if (!isSafeName(runName)) fail('Provide --run <run-name>.');
  const events = readEvents(projectDir, runName);
  const state = foldState(events);
  const check = loadAndValidateWorkflow(state.workflowPath);
  if (!check.valid) fail(`Workflow changed or invalid: ${state.workflowPath}`, { errors: check.errors });

  const lines = [`Run: ${runName} (${check.workflow.name})`];
  if (state.worktreePath) {
    lines.push(`Worktree: ${state.worktreePath} (branch: ${state.branch || '?'})`);
  }
  for (const step of check.workflow.steps) {
    const info = state.steps[step.id];
    let mark = '○';
    let detail = '';
    if (info) {
      if (info.status === 'passed') {
        mark = '✓';
        detail = info.summary ? ` — ${info.summary}` : '';
      } else if (info.status === 'active') {
        if (info.waiting) {
          mark = '⏸';
          detail = ` (waiting for decision: ${info.waiting.question})`;
        } else {
          mark = '▶';
          detail = ` (round ${info.round || 1}/${step.maxRounds || 1})`;
        }
      } else if (info.status === 'failed') {
        mark = '✗';
        detail = ` (failed round ${info.round || 1}/${step.maxRounds || 1})`;
      }
    }
    lines.push(`  ${mark} ${step.id}: ${step.title}${detail}`);
  }
  process.stdout.write(lines.join('\n') + '\n');
}

function cmdAttach(flags) {
  const projectDir = resolveProjectDir(flags.project);
  const runName = flags.run;
  if (!isSafeName(runName)) fail('Provide --run <run-name>.');
  if (!hasTmux()) fail('tmux is not installed. Install it first (e.g. brew install tmux).');
  const events = readEvents(projectDir, runName);
  const state = foldState(events);
  const session = state.tmuxSession || tmuxSessionName(runName);
  if (!tmuxHasSession(session)) {
    fail(`No live tmux session "${session}" found for run "${runName}".`);
  }
  const res = spawnSync('tmux', ['attach-session', '-t', session], { stdio: 'inherit' });
  if (typeof res.status === 'number' && res.status !== 0) {
    process.exit(res.status);
  }
}

function cmdCleanup(flags) {
  const projectDir = resolveProjectDir(flags.project);
  const runName = flags.run;
  if (!isSafeName(runName)) fail('Provide --run <run-name>.');
  const events = readEvents(projectDir, runName);
  const state = foldState(events);
  const tmuxAlive = state.tmuxSession ? tmuxHasSession(state.tmuxSession) : false;
  if (flags['kill-session'] && tmuxAlive) {
    spawnSync('tmux', ['kill-session', '-t', state.tmuxSession], { stdio: 'ignore' });
  }
  if (!state.worktreePath) {
    printJson({
      ok: true,
      run: runName,
      removed: false,
      message: 'No active worktree for this run.',
      ...(state.tmuxSession ? { tmuxSession: state.tmuxSession, tmuxAlive: flags['kill-session'] ? false : tmuxAlive } : {}),
    });
    return;
  }
  const forceFlag = flags.force ? ' --force' : '';
  try {
    execSync(`git worktree remove${forceFlag} ${JSON.stringify(state.worktreePath)}`, {
      cwd: projectDir,
      stdio: 'pipe',
      encoding: 'utf8',
    });
  } catch (err) {
    fail(`Failed to remove worktree: ${(err.stderr || err.message || '').toString().trim()}`);
  }
  appendEvent(projectDir, runName, { type: 'worktree.removed', worktreePath: state.worktreePath });
  printJson({
    ok: true,
    run: runName,
    removed: true,
    worktreePath: state.worktreePath,
    branch: state.branch,
    ...(state.tmuxSession ? { tmuxSession: state.tmuxSession, tmuxAlive: flags['kill-session'] ? false : tmuxAlive } : {}),
  });
}

async function main() {
  const { positionals, flags } = parseArgs(process.argv.slice(2));
  const cmd = positionals.shift();
  switch (cmd) {
    case 'list': return cmdList(flags);
    case 'verify': return cmdVerify(positionals, flags);
    case 'init': return await cmdInit(positionals, flags);
    case 'next': return cmdNext(flags);
    case 'wait': return await cmdWait(positionals, flags);
    case 'decide': return cmdDecide(positionals, flags);
    case 'done': return cmdDone(positionals, flags);
    case 'status': return cmdStatus(flags);
    case 'attach': return cmdAttach(flags);
    case 'cleanup': return cmdCleanup(flags);
    default:
      fail('Usage: workflow.mjs <list | verify <wf> | init <wf> --name <run> [--worktree] | next --run <run> | done <step> --run <run> | status --run <run> | attach --run <run> | cleanup --run <run>>');
  }
}

main();
