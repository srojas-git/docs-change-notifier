#!/usr/bin/env node
// Builds the DOCS-NOTIFY payload from git history. Usage:
//   node scripts/notify/build-payload.mjs --out payload.json [--repo r] [--branch b] [--before sha] [--after sha]
// Env fallbacks: GITHUB_REPOSITORY, BRANCH/GITHUB_REF_NAME, BEFORE_SHA, AFTER_SHA, COMMIT_MESSAGE, COMMITTED_AT.
// Exit codes: 0 ok (payload written, or nothing to notify), 1 validation error.
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync, appendFileSync } from 'node:fs';
import { parseArgs } from 'node:util';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  EMPTY_TREE, ZERO_SHA, UserError, parseMarker, parseNameStatusZ, buildChanges,
  buildPayload, countsBySection,
} from './lib.mjs';

const git = (...args) => execFileSync('git', args, { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });

function setOutput(name, value) {
  if (process.env.GITHUB_OUTPUT) appendFileSync(process.env.GITHUB_OUTPUT, `${name}=${value}\n`);
}

function main() {
  const { values: a } = parseArgs({
    options: {
      out: { type: 'string' }, repo: { type: 'string' }, branch: { type: 'string' },
      before: { type: 'string' }, after: { type: 'string' },
    },
  });
  const env = process.env;
  const repo = a.repo ?? env.GITHUB_REPOSITORY;
  const branch = a.branch ?? env.BRANCH ?? env.GITHUB_REF_NAME;
  const before = a.before ?? env.BEFORE_SHA;
  const after = a.after ?? env.AFTER_SHA;
  if (!a.out) throw new UserError('Missing --out <payload.json>.');
  if (!before || !after) throw new UserError('Missing before/after SHA (--before/--after or BEFORE_SHA/AFTER_SHA).');

  const message = env.COMMIT_MESSAGE ?? git('log', '-1', '--format=%B', after);
  setOutput('has_payload', 'false');
  const marker = parseMarker(message);
  if (marker.status === 'none') {
    console.log('No DOCS-NOTIFY marker; nothing to notify.');
    return;
  }
  if (marker.status === 'error') throw new UserError(marker.error);

  const base = ZERO_SHA.test(before) ? EMPTY_TREE : before;
  const raw = git('diff', '--name-status', '-M', '-z', base, after, '--', 'content/');
  const entries = parseNameStatusZ(raw);
  const config = JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), '..', '..', 'config', 'sections.json'), 'utf8'));
  const readFile = (rev, path) => git('show', `${rev === 'before' ? base : after}:${path}`);
  const { changes, findings } = buildChanges(entries, readFile, config);
  for (const f of findings) console.log(`::warning::${f}`);
  if (changes.length === 0) return;

  const committedAt = env.COMMITTED_AT ?? git('log', '-1', '--format=%cI', after).trim();
  const payload = buildPayload({ repo, branch, commitSha: after, committedAt, summary: marker.summary, changes });
  writeFileSync(a.out, JSON.stringify(payload, null, 2) + '\n');

  console.log(`Payload written: ${changes.length} change(s), summary ${marker.summary.length} chars.`);
  for (const [s, c] of Object.entries(countsBySection(changes))) {
    console.log(`  ${s}: ${c.added} added, ${c.updated} updated, ${c.removed} removed`);
  }
  setOutput('has_payload', 'true');
  setOutput('change_count', String(changes.length));
}

try {
  main();
} catch (err) {
  if (err instanceof UserError) {
    console.error(`::error::${err.message}`);
    process.exit(1);
  }
  console.error(`::error::${err.message}`);
  process.exit(1);
}
