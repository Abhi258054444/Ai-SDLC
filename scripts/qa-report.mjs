// Turns <qa-dir>/test-cases.md + qa-results.jsonl into <qa-dir>/qa-report.html. No dependencies.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const STATUSES = ['pass', 'fail', 'blocked', 'not-run', 'parked'];
const HEADING = /^### (TC-[A-Z0-9]+|AR-[0-9]+|QA-[0-9]+|BUILD-[0-9]+) — (.+?)\s{2,}(P[12]) · (\S+) · (\S+)$/;

const qaDir = path.resolve(process.argv[2] || '');
const here = path.dirname(fileURLToPath(import.meta.url));

function readIfExists(file) {
  try { return fs.readFileSync(file, 'utf8'); } catch (e) { return ''; }
}

function parseCases(text) {
  const cases = [];
  let current = null;
  for (const line of text.split(/\r?\n/)) {
    if (line.startsWith('### ')) {
      const m = HEADING.exec(line);
      current = m ? { id: m[1], title: m[2], priority: m[3], kind: m[4], devices: m[5], source: '', dependsOn: '' } : null;
      if (current) cases.push(current);
    } else if (line.startsWith('#')) {
      current = null;
    } else if (current) {
      let m;
      if ((m = /^Source:\s*(.*)$/.exec(line))) current.source = m[1];
      else if ((m = /^Depends on:\s*(.*)$/.exec(line))) current.dependsOn = m[1];
    }
  }
  return cases;
}

function parseResults(text) {
  const rows = [];
  const lines = text.split(/\r?\n/);
  lines.forEach((raw, index) => {
    const n = index + 1;
    if (raw.trim() === '') return;
    let obj;
    try { obj = JSON.parse(raw); } catch (e) {
      console.error('qa-report: skipped line ' + n + ': not valid JSON');
      return;
    }
    if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) {
      console.error('qa-report: skipped line ' + n + ': not a JSON object');
      return;
    }
    for (const key of ['id', 'device', 'round', 'status']) {
      if (obj[key] === undefined || obj[key] === null || obj[key] === '') {
        console.error('qa-report: skipped line ' + n + ': missing ' + key);
        return;
      }
    }
    const round = Number(obj.round);
    if (!Number.isInteger(round) || round < 1) {
      console.error('qa-report: skipped line ' + n + ': round not a number');
      return;
    }
    if (!STATUSES.includes(obj.status)) {
      console.error('qa-report: skipped line ' + n + ': unknown status ' + JSON.stringify(String(obj.status)));
      return;
    }
    rows.push({ ...obj, id: String(obj.id), device: String(obj.device), round, line: n });
  });
  return rows;
}

function str(value) {
  return value === undefined || value === null ? '' : String(value);
}

// Normalize media/log paths so qa-report.html (inside qaDir) always receives <qaDir>-relative links,
// even if qa-results.jsonl recorded a repo-root prefix such as docs/superpowers/qa/<feature>/...
function normalizeRelPath(raw) {
  const clean = str(raw).trim().replace(/\\/g, '/').replace(/^\.\//, '');
  if (!clean) return '';
  if (fs.existsSync(path.join(qaDir, clean))) return clean;

  const abs = path.resolve(clean);
  const relFromQaDir = path.relative(qaDir, abs).replace(/\\/g, '/');
  if (relFromQaDir && !relFromQaDir.startsWith('..') && fs.existsSync(path.join(qaDir, relFromQaDir))) {
    return relFromQaDir;
  }

  const marker = clean.match(/(?:^|\/)((?:videos|shots|logs|figma)\/.+)$/);
  if (marker && fs.existsSync(path.join(qaDir, marker[1]))) {
    return marker[1];
  }
  return marker ? marker[1] : clean;
}

function checkMediaFile(relPath, missingFiles, id, field) {
  if (!relPath) return false;
  if (!fs.existsSync(path.join(qaDir, relPath))) {
    missingFiles.push({ id, field, path: relPath });
    return true;
  }
  return false;
}

// Figma frame image(s) for node id string or array: figma/<id with ':' replaced by '-'>.png, only if present.
function figmaImagePaths(figma) {
  const list = Array.isArray(figma)
    ? figma
    : (typeof figma === 'string' && figma.includes(',') ? figma.split(',') : [figma]);
  const resolved = [];
  for (const entry of list) {
    const rawId = str(entry).trim();
    if (!rawId) continue;
    const name = rawId.replace(/:/g, '-');
    if (!/^[A-Za-z0-9._-]+$/.test(name) || name.startsWith('.')) continue;
    const rel = 'figma/' + name + '.png';
    if (fs.existsSync(path.join(qaDir, rel)) && !resolved.some((x) => x.path === rel)) {
      resolved.push({ id: rawId, path: rel });
    }
  }
  return resolved;
}

function formatFigmaField(figma) {
  return Array.isArray(figma) ? figma.map((v) => str(v).trim()).filter(Boolean).join(', ') : str(figma);
}

function buildItems(cases, rows) {
  const byId = new Map();
  for (const c of cases) byId.set(c.id, { ...c, rows: [] });
  for (const r of rows) {
    if (!byId.has(r.id)) {
      byId.set(r.id, {
        id: r.id, title: str(r.title), priority: str(r.priority), kind: '', devices: '',
        source: '', dependsOn: '', rows: [],
      });
    }
    byId.get(r.id).rows.push(r);
  }
  const items = [];
  const missingFiles = [];
  for (const it of byId.values()) {
    const sorted = it.rows.slice().sort((a, b) => a.round - b.round || a.line - b.line);
    const devices = {};
    for (const name of it.devices.split('+')) {
      if (name) devices[name] = { status: 'not-run', round: 0 };
    }
    for (const r of sorted) {
      // later rounds overwrite earlier ones, so the last row per device is the latest round
      devices[r.device] = r;
    }
    const deviceList = {};
    for (const d of Object.keys(devices)) {
      const r = devices[d];
      const video = normalizeRelPath(r.video);
      const screenshot = normalizeRelPath(r.screenshot);
      const log = normalizeRelPath(r.log);
      checkMediaFile(video, missingFiles, it.id, d + '.video');
      checkMediaFile(screenshot, missingFiles, it.id, d + '.screenshot');
      checkMediaFile(log, missingFiles, it.id, d + '.log');
      const resolvedFigma = figmaImagePaths(r.figma);
      deviceList[d] = {
        status: r.status, round: r.round, video, screenshot,
        figma: formatFigmaField(r.figma), evidence: str(r.evidence), log,
        figmaImage: resolvedFigma.length ? resolvedFigma[0].path : '',
        figmaImages: resolvedFigma,
      };
    }
    const statuses = Object.values(deviceList).map((d) => d.status);
    let status = 'not-run';
    if (statuses.length) {
      status = ['fail', 'blocked', 'parked', 'not-run', 'pass'].find((s) => statuses.includes(s));
    }
    // Reopened (rule 14): a line's fix_commit is the fix that line tests, so the count is the number of distinct
    // rounds with a fail line whose fix_commit is set (any device; phone and tablet in one round count once).
    const reopenRounds = new Set();
    for (const r of it.rows) {
      if (r.status === 'fail' && r.fix_commit) reopenRounds.add(r.round);
    }
    const reopened = reopenRounds.size;
    // Fixed in a round: a fail followed by a pass on the same device.
    let fixedInRound = false;
    const perDevice = {};
    for (const r of sorted) (perDevice[r.device] = perDevice[r.device] || []).push(r);
    for (const list of Object.values(perDevice)) {
      let failed = false;
      for (const r of list) {
        if (r.status === 'fail') failed = true;
        else if (r.status === 'pass' && failed) fixedInRound = true;
      }
    }
    const debugRows = sorted.filter((r) => r.debug);
    const debug = debugRows.length ? str(debugRows[debugRows.length - 1].debug) : '';
    items.push({
      id: it.id, title: it.title, priority: it.priority || str(sorted.length ? sorted[sorted.length - 1].priority : ''),
      kind: it.kind, devices: it.devices, source: it.source, dependsOn: it.dependsOn,
      status, deviceStatus: deviceList, reopened, fixedInRound,
      debugged: debugRows.length > 0, debug,
      history: sorted.map((r) => ({
        round: r.round, device: r.device, status: r.status, evidence: str(r.evidence),
        fixCommit: str(r.fix_commit), figma: formatFigmaField(r.figma),
      })),
    });
  }
  return { items, missingFiles };
}

function main() {
  if (!fs.existsSync(qaDir) || !fs.statSync(qaDir).isDirectory()) {
    console.error('usage: qa-report.sh <qa-dir>');
    process.exit(2);
  }
  const cases = parseCases(readIfExists(path.join(qaDir, 'test-cases.md')));
  const rows = parseResults(readIfExists(path.join(qaDir, 'qa-results.jsonl')));
  const { items, missingFiles } = buildItems(cases, rows);
  for (const m of missingFiles) {
    console.error('qa-report: warning: missing media for ' + m.id + ' (' + m.field + '): ' + m.path);
  }
  const totals = {};
  for (const s of STATUSES) totals[s] = items.filter((i) => i.status === s).length;
  const data = {
    items,
    totals,
    missingFiles,
    rounds: rows.reduce((max, r) => Math.max(max, r.round), 0),
    debugged: items.filter((i) => i.debugged).length,
  };
  const template = fs.readFileSync(path.join(here, 'qa-report-template.html'), 'utf8');
  const json = JSON.stringify(data).replace(/</g, '\\u003c');
  const html = template.split('/*__DATA__*/').join(json);
  const out = path.join(qaDir, 'qa-report.html');
  fs.writeFileSync(out, html);
  console.log('qa-report: ' + out + ' (' + items.length + ' items)');
}

main();
