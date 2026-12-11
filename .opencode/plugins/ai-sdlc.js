/**
 * ai-sdlc plugin for OpenCode.ai
 *
 * Adapted from the superpowers OpenCode plugin.
 * MIT License, Copyright (c) 2025 Jesse Vincent
 * https://github.com/obra/superpowers
 *
 * Skills registration only; no bootstrap/system text is injected (the
 * superpowers plugin already does that).
 *
 * V1 (opencode): named export AiSdlcPlugin adds the skills dir to
 * config.skills.paths.
 * V2 (opencode2): default export { id, setup } registers each
 * skills/<name>/SKILL.md through ctx.skill.transform().
 */

import path from 'path';
import fs from 'fs';
import { fileURLToPath } from 'url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

const aiSdlcSkillsDir = path.resolve(__dirname, '../../skills');

// Simple frontmatter extraction. Handles plain `key: value` lines, quoted
// values, YAML block scalar markers with indented continuation lines, and
// CRLF. Not a full YAML parser.
const extractAndStripFrontmatter = (content) => {
  const match = content.match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n?([\s\S]*)$/);
  if (!match) return { frontmatter: {}, content };

  const frontmatterStr = match[1];
  const body = match[2];
  const frontmatter = {};
  let lastKey = null;

  for (const rawLine of frontmatterStr.split('\n')) {
    const line = rawLine.replace(/\r$/, '');
    const colonIdx = line.indexOf(':');
    if (colonIdx > 0 && !/^\s/.test(line)) {
      const key = line.slice(0, colonIdx).trim();
      const value = line.slice(colonIdx + 1).trim();
      frontmatter[key] = /^(>[+-]?|\|[+-]?)$/.test(value) ? '' : value;
      lastKey = key;
    } else if (lastKey !== null && line.trim() !== '') {
      frontmatter[lastKey] = `${frontmatter[lastKey]} ${line.trim()}`.trim();
    }
  }

  for (const key of Object.keys(frontmatter)) {
    frontmatter[key] = frontmatter[key].replace(/^(["'])([\s\S]*)\1$/, '$2');
  }

  return { frontmatter, content: body };
};

/**
 * V1 Plugin Function: config hook registers the skills path.
 */
export const AiSdlcPlugin = async () => {
  return {
    config: async (config) => {
      // V2: skills is a flat array; setup() handles V2 registration
      if (Array.isArray(config.skills)) return;

      config.skills = config.skills || {};
      config.skills.paths = config.skills.paths || [];
      if (!config.skills.paths.includes(aiSdlcSkillsDir)) {
        config.skills.paths.push(aiSdlcSkillsDir);
      }
    }
  };
};

/**
 * V2 Setup Function: registers every skills/<name>/SKILL.md natively.
 */
async function setup(ctx) {
  // V1 also invokes default.setup with a V1-shaped ctx lacking the skill
  // domain; return quietly, V1 is served by the AiSdlcPlugin named export.
  if (!ctx || !ctx.skill || typeof ctx.skill.transform !== 'function') {
    return;
  }

  try {
    const skills = [];
    if (fs.existsSync(aiSdlcSkillsDir)) {
      for (const entry of fs.readdirSync(aiSdlcSkillsDir, { withFileTypes: true })) {
        if (!entry.isDirectory() || entry.name.startsWith('.')) continue;
        const skillPath = path.join(aiSdlcSkillsDir, entry.name, 'SKILL.md');
        if (!fs.existsSync(skillPath)) continue;
        const { frontmatter, content } = extractAndStripFrontmatter(fs.readFileSync(skillPath, 'utf8'));
        skills.push({
          id: entry.name,
          name: frontmatter.name || entry.name,
          ...(frontmatter.description ? { description: frontmatter.description } : {}),
          path: skillPath,
          content,
        });
      }
    }
    await ctx.skill.transform((draft) => {
      // Contain failures per skill so one rejected payload does not disable
      // the whole plugin.
      for (const skill of skills) {
        try {
          draft.add(skill);
        } catch (err) {
          console.error(`[ai-sdlc] skill "${skill.id}" rejected by host, skipping:`, err);
        }
      }
    });
  } catch (err) {
    console.error('[ai-sdlc] skill registration failed:', err);
  }
}

export default {
  id: 'ai-sdlc',
  server: AiSdlcPlugin,
  setup,
};
