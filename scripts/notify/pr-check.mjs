#!/usr/bin/env node
// PR validation (no secrets). Env: PR_TITLE, PR_BODY, BASE_SHA, HEAD_SHA.
import { execFileSync } from 'node:child_process';
import { readFileSync, appendFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkPrText, parseMarker, parseNameStatusZ, buildChanges, countsBySection, UserError } from './lib.mjs';

const git = (...args) => execFileSync('git', args, { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
const note = (text) => process.env.GITHUB_STEP_SUMMARY && appendFileSync(process.env.GITHUB_STEP_SUMMARY, text + '\n');

function fail(msg) {
  console.error(`::error::${msg}`);
  note(`### Docs PR check\nFAILED: ${msg}`);
  process.exit(1);
}

const title = process.env.PR_TITLE ?? '';
const body = process.env.PR_BODY ?? '';
const marker = checkPrText(title, body);
if (marker.status === 'none') {
  console.log('PR title has no DOCS-NOTIFY marker: merging will NOT notify subscribers.');
  note('### Docs PR check\nNo `DOCS-NOTIFY:` marker in the PR title: merging will **not** notify subscribers.');
  process.exit(0);
}
if (marker.status === 'error') fail(marker.error);

try {
  const { BASE_SHA: base, HEAD_SHA: head } = process.env;
  if (!base || !head) throw new UserError('Missing BASE_SHA/HEAD_SHA.');
  const mergeBase = git('merge-base', base, head).trim();
  const entries = parseNameStatusZ(git('diff', '--name-status', '-M', '-z', mergeBase, head, '--', 'content/'));
  const config = JSON.parse(readFileSync(join(dirname(fileURLToPath(import.meta.url)), '..', '..', 'config', 'sections.json'), 'utf8'));
  const readFile = (rev, p) => git('show', `${rev === 'before' ? mergeBase : head}:${p}`);
  const { changes, findings } = buildChanges(entries, readFile, config);
  for (const f of findings) console.log(`::warning::${f}`);
  const lines = Object.entries(countsBySection(changes)).map(([s, c]) => `- ${s}: ${c.added} added, ${c.updated} updated, ${c.removed} removed`);
  console.log(`OK: summary ${marker.summary.length} chars, ${changes.length} change(s).`);
  note(`### Docs PR check\nOK: DOCS-NOTIFY summary is ${marker.summary.length} characters; ${changes.length} change(s).\n${lines.join('\n')}`);
} catch (err) {
  fail(err.message);
}
