// Pure functions for building the DOCS-NOTIFY payload. No I/O, no git.
export const MARKER = 'DOCS-NOTIFY:';
export const MAX_SUMMARY = 2000;
export const MAX_CHANGES = 200;
export const MAX_TITLE = 255;
export const MAX_PATH = 255;
export const EMPTY_TREE = '4b825dc642cb6eb9a060e54bf8d69288fbee4904';
export const ZERO_SHA = /^0{40}$/;

export class UserError extends Error {}

/** The message must START with the exact marker (case-sensitive, no leading whitespace). */
export function parseMarker(message) {
  const msg = String(message ?? '').replace(/\r\n?/g, '\n');
  if (!msg.startsWith(MARKER)) return { status: 'none' };
  const summary = msg.slice(MARKER.length).trim();
  if (summary === '') {
    return { status: 'error', error: 'DOCS-NOTIFY marker found but the summary is blank.' };
  }
  if (summary.length > MAX_SUMMARY) {
    return {
      status: 'error',
      error: `DOCS-NOTIFY summary is ${summary.length} characters; the maximum is ${MAX_SUMMARY}.`,
    };
  }
  return { status: 'ok', summary };
}

/** Minimal front matter parser: `key: value` lines between two --- lines. */
export function parseFrontMatter(text) {
  const lines = String(text ?? '').replace(/^﻿/, '').replace(/\r\n?/g, '\n').split('\n');
  const out = {};
  if (lines[0].trim() !== '---') return out;
  for (let i = 1; i < lines.length; i++) {
    if (lines[i].trim() === '---') return out;
    const m = /^([A-Za-z0-9_-]+)\s*:\s*(.*)$/.exec(lines[i]);
    if (m) out[m[1]] = stripQuotes(m[2].trim());
  }
  return out; // unterminated block: keep what was read
}

function stripQuotes(v) {
  if (v.length >= 2 && ((v[0] === '"' && v.at(-1) === '"') || (v[0] === "'" && v.at(-1) === "'"))) {
    return v.slice(1, -1);
  }
  return v;
}

/** Parses `git diff --name-status -M -z` output into [{code, path, oldPath?}]. */
export function parseNameStatusZ(raw) {
  const parts = String(raw ?? '').split('\0');
  if (parts.at(-1) === '') parts.pop();
  const out = [];
  for (let i = 0; i < parts.length; ) {
    const status = parts[i++];
    const code = status[0];
    if (code === 'R' || code === 'C') {
      out.push({ code, oldPath: parts[i++], path: parts[i++] });
    } else {
      out.push({ code, path: parts[i++] });
    }
  }
  return out;
}

/** A..Z git status -> payload changeType. R is handled by expandRenames before this. */
export function mapStatus(code) {
  switch (code) {
    case 'A': return 'added';
    case 'M': return 'updated';
    case 'T': return 'updated';
    case 'D': return 'removed';
    default: throw new UserError(`Unsupported git status "${code}".`);
  }
}

/**
 * Rename decision: removed(old) + added(new). The old URL stops existing and a new one appears,
 * so subscribers should see both. Copies (C) count as added.
 */
export function expandRenames(entries) {
  const out = [];
  for (const e of entries) {
    if (e.code === 'R') {
      out.push({ code: 'D', path: e.oldPath });
      out.push({ code: 'A', path: e.path });
    } else if (e.code === 'C') {
      out.push({ code: 'A', path: e.path });
    } else {
      out.push(e);
    }
  }
  return out;
}

/** Only content/**.md counts. Others (.gitkeep, images, ...) are ignored. */
export function isContentMarkdown(path) {
  return typeof path === 'string' && path.startsWith('content/') && path.endsWith('.md');
}

export function sectionOf(path, config) {
  const segs = path.split('/');
  if (segs.length < 3) {
    throw new UserError(`${path}: markdown files must live in a section folder (content/<section>/...).`);
  }
  const section = segs[1];
  if (!Object.prototype.hasOwnProperty.call(config.sections, section)) {
    const known = Object.keys(config.sections).join(', ');
    throw new UserError(`${path}: unknown section "${section}". Known sections: ${known}.`);
  }
  return section;
}

export function buildUrl(baseUrl, section, slug) {
  if (!/^[A-Za-z0-9._~-]+$/.test(slug)) {
    throw new UserError(`Invalid slug "${slug}": use letters, digits, dot, underscore, tilde or hyphen.`);
  }
  return `${baseUrl.replace(/\/+$/, '')}/${section}/${slug}`;
}

function fallbackSlug(path) {
  return path.split('/').at(-1).replace(/\.md$/, '');
}

/**
 * entries: [{code, path, oldPath?}] straight from git (renames not yet expanded).
 * readFile(rev, path) -> string (rev is 'after' or 'before').
 */
export function buildChanges(entries, readFile, config) {
  const findings = [];
  const expanded = expandRenames(entries);
  if (entries.some((e) => e.code === 'R' && isContentMarkdown(e.path) && isContentMarkdown(e.oldPath))) {
    findings.push('Rename detected: reported as one "removed" (old path) plus one "added" (new path).');
  }
  const byPath = new Map();
  for (const e of expanded) {
    if (!isContentMarkdown(e.path)) continue;
    const section = sectionOf(e.path, config);
    const changeType = mapStatus(e.code);
    const rev = changeType === 'removed' ? 'before' : 'after';
    let fm;
    try {
      fm = parseFrontMatter(readFile(rev, e.path));
    } catch (err) {
      throw new UserError(`${e.path}: cannot read file at ${rev} revision (${err.message}).`);
    }
    const title = (fm.title ?? '').trim();
    if (!title) throw new UserError(`${e.path}: front matter "title" is missing.`);
    if (title.length > MAX_TITLE) throw new UserError(`${e.path}: title exceeds ${MAX_TITLE} characters.`);
    if (e.path.length > MAX_PATH) throw new UserError(`${e.path}: path exceeds ${MAX_PATH} characters.`);
    const slug = (fm.slug ?? '').trim() || fallbackSlug(e.path);
    byPath.set(e.path, {
      path: e.path,
      section,
      title,
      url: buildUrl(config.baseUrl, section, slug),
      changeType,
    });
  }
  const changes = [...byPath.values()].sort((a, b) => a.path.localeCompare(b.path));
  if (changes.length > MAX_CHANGES) {
    throw new UserError(`${changes.length} changes exceed the limit of ${MAX_CHANGES} per notification.`);
  }
  if (changes.length === 0) {
    findings.push('DOCS-NOTIFY marker present but no content/**/*.md changes; nothing to notify.');
  }
  return { changes, findings };
}

export function normalizeCommittedAt(value) {
  const d = new Date(value);
  if (!value || Number.isNaN(d.getTime())) throw new UserError(`Invalid committedAt "${value}".`);
  return d.toISOString();
}

export function buildPayload({ repo, branch, commitSha, committedAt, summary, changes }) {
  if (!repo) throw new UserError('Missing repo (GITHUB_REPOSITORY).');
  if (!branch) throw new UserError('Missing branch.');
  if (!/^[0-9a-fA-F]{40}$/.test(commitSha ?? '')) throw new UserError('commitSha must be 40 hex characters.');
  return { repo, branch, commitSha, committedAt: normalizeCommittedAt(committedAt), summary, changes };
}

export function countsBySection(changes) {
  const counts = {};
  for (const c of changes) {
    counts[c.section] ??= { added: 0, updated: 0, removed: 0 };
    counts[c.section][c.changeType]++;
  }
  return counts;
}

/** PR title + body as the future squash message (default squash text: title, blank line, body). */
export function checkPrText(title, body) {
  const message = `${title ?? ''}\n\n${body ?? ''}`;
  return parseMarker(message.trim() === '' ? '' : message);
}
