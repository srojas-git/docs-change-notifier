import test from 'node:test';
import assert from 'node:assert/strict';
import {
  parseMarker, parseFrontMatter, parseNameStatusZ, mapStatus, expandRenames, isContentMarkdown,
  sectionOf, buildUrl, buildChanges, buildPayload, countsBySection, normalizeCommittedAt, UserError,
} from '../lib.mjs';

const config = {
  baseUrl: 'https://docs.example.com/',
  sections: { 'api-reference': 'API reference', guides: 'Guides', tutorials: 'Tutorials' },
};
const fm = (title, slug) => `---\ntitle: ${title}\n${slug ? `slug: ${slug}\n` : ''}---\n# body\n`;

test('marker: exact match yields trimmed multi-line summary', () => {
  const r = parseMarker('DOCS-NOTIFY:  Line one\nLine two\n\n');
  assert.deepEqual(r, { status: 'ok', summary: 'Line one\nLine two' });
});
test('marker: lowercase, leading whitespace, mid-text are not markers', () => {
  for (const m of ['docs-notify: x', ' DOCS-NOTIFY: x', '\nDOCS-NOTIFY: x', 'fix\nDOCS-NOTIFY: x', 'DOCS-NOTIFY x', '']) {
    assert.equal(parseMarker(m).status, 'none', JSON.stringify(m));
  }
});
test('marker: blank summary is an error', () => {
  assert.equal(parseMarker('DOCS-NOTIFY:').status, 'error');
  assert.equal(parseMarker('DOCS-NOTIFY:  \n\n').status, 'error');
});
test('marker: length limit 2000 inclusive', () => {
  assert.equal(parseMarker('DOCS-NOTIFY: ' + 'a'.repeat(2000)).status, 'ok');
  assert.equal(parseMarker('DOCS-NOTIFY: ' + 'a'.repeat(2001)).status, 'error');
});
test('marker: CRLF normalized', () => {
  assert.equal(parseMarker('DOCS-NOTIFY: a\r\nb').summary, 'a\nb');
});

test('front matter: quotes, spacing, missing block', () => {
  assert.deepEqual(parseFrontMatter('---\ntitle: "Hello: world"\nslug:  \'x-y\'\n---\nbody: no'), { title: 'Hello: world', slug: 'x-y' });
  assert.deepEqual(parseFrontMatter('# no front matter\ntitle: x'), {});
  assert.deepEqual(parseFrontMatter('---\r\ntitle: A\r\n---\r\n'), { title: 'A' });
});

test('status mapping', () => {
  assert.equal(mapStatus('A'), 'added');
  assert.equal(mapStatus('M'), 'updated');
  assert.equal(mapStatus('D'), 'removed');
  assert.throws(() => mapStatus('U'), UserError);
});

test('name-status -z parsing incl. rename', () => {
  const raw = 'A\0content/guides/a.md\0R087\0content/guides/old.md\0content/tutorials/new.md\0D\0content/.gitkeep\0';
  assert.deepEqual(parseNameStatusZ(raw), [
    { code: 'A', path: 'content/guides/a.md' },
    { code: 'R', oldPath: 'content/guides/old.md', path: 'content/tutorials/new.md' },
    { code: 'D', path: 'content/.gitkeep' },
  ]);
  assert.deepEqual(parseNameStatusZ(''), []);
});

test('rename expands to removed old + added new', () => {
  assert.deepEqual(expandRenames([{ code: 'R', oldPath: 'o', path: 'n' }]), [{ code: 'D', path: 'o' }, { code: 'A', path: 'n' }]);
});

test('content markdown filter', () => {
  assert.ok(isContentMarkdown('content/guides/a.md'));
  assert.ok(!isContentMarkdown('content/.gitkeep'));
  assert.ok(!isContentMarkdown('content/guides/img.png'));
  assert.ok(!isContentMarkdown('docs/a.md'));
});

test('section validation', () => {
  assert.equal(sectionOf('content/guides/a.md', config), 'guides');
  assert.equal(sectionOf('content/guides/sub/a.md', config), 'guides');
  assert.throws(() => sectionOf('content/blog/a.md', config), /unknown section "blog"/);
  assert.throws(() => sectionOf('content/a.md', config), /section folder/);
  assert.throws(() => sectionOf('content/constructor/a.md', config), /unknown section/);
});

test('url building', () => {
  assert.equal(buildUrl('https://docs.example.com/', 'guides', 'getting-started'), 'https://docs.example.com/guides/getting-started');
  assert.throws(() => buildUrl('https://docs.example.com', 'guides', 'a b'), /Invalid slug/);
  assert.throws(() => buildUrl('https://docs.example.com', 'guides', '../x/y'), /Invalid slug/);
});

test('buildChanges: A/M/D/R, ignores, slug fallback, before-rev for removed', () => {
  const files = {
    'after:content/guides/new.md': fm('New page', 'new-page'),
    'after:content/guides/upd.md': fm('"Updated"'),
    'before:content/tutorials/gone.md': fm('Gone', 'gone'),
    'before:content/guides/old.md': fm('Old', 'old'),
    'after:content/api-reference/moved.md': fm('Moved', 'moved'),
  };
  const readFile = (rev, p) => {
    const v = files[`${rev}:${p}`];
    if (v === undefined) throw new Error('not found');
    return v;
  };
  const entries = [
    { code: 'A', path: 'content/guides/new.md' },
    { code: 'M', path: 'content/guides/upd.md' },
    { code: 'D', path: 'content/tutorials/gone.md' },
    { code: 'R', oldPath: 'content/guides/old.md', path: 'content/api-reference/moved.md' },
    { code: 'A', path: 'content/.gitkeep' },
    { code: 'A', path: 'content/guides/pic.png' },
  ];
  const { changes, findings } = buildChanges(entries, readFile, config);
  assert.deepEqual(changes.map((c) => [c.path, c.changeType, c.url]), [
    ['content/api-reference/moved.md', 'added', 'https://docs.example.com/api-reference/moved'],
    ['content/guides/new.md', 'added', 'https://docs.example.com/guides/new-page'],
    ['content/guides/old.md', 'removed', 'https://docs.example.com/guides/old'],
    ['content/guides/upd.md', 'updated', 'https://docs.example.com/guides/upd'],
    ['content/tutorials/gone.md', 'removed', 'https://docs.example.com/tutorials/gone'],
  ]);
  assert.equal(changes[3].title, 'Updated');
  assert.ok(findings.some((f) => /Rename/.test(f)));
  assert.deepEqual(countsBySection(changes).guides, { added: 1, updated: 1, removed: 1 });
});

test('buildChanges: missing title, unknown section, unreadable file fail', () => {
  const ok = () => '---\nslug: x\n---\n';
  assert.throws(() => buildChanges([{ code: 'A', path: 'content/guides/a.md' }], ok, config), /title/);
  assert.throws(() => buildChanges([{ code: 'A', path: 'content/blog/a.md' }], () => fm('T'), config), /unknown section/);
  assert.throws(() => buildChanges([{ code: 'A', path: 'content/guides/a.md' }], () => { throw new Error('x'); }, config), /cannot read/);
});

test('buildChanges: limit of 200, dedupe, zero changes finding', () => {
  const mk = (n) => Array.from({ length: n }, (_, i) => ({ code: 'A', path: `content/guides/p${i}.md` }));
  assert.equal(buildChanges(mk(200), () => fm('T'), config).changes.length, 200);
  assert.throws(() => buildChanges(mk(201), () => fm('T'), config), /exceed the limit of 200/);
  const dup = [{ code: 'A', path: 'content/guides/a.md' }, { code: 'M', path: 'content/guides/a.md' }];
  assert.equal(buildChanges(dup, () => fm('T'), config).changes.length, 1);
  const none = buildChanges([{ code: 'A', path: 'content/.gitkeep' }], () => '', config);
  assert.equal(none.changes.length, 0);
  assert.ok(none.findings.length > 0);
});

test('buildChanges: title length limit', () => {
  assert.throws(() => buildChanges([{ code: 'A', path: 'content/guides/a.md' }], () => fm('x'.repeat(256)), config), /255/);
});

test('payload shape and committedAt normalization', () => {
  const p = buildPayload({
    repo: 'acme/payments-docs', branch: 'main', commitSha: 'a'.repeat(40),
    committedAt: '2026-12-01T10:15:30+00:00', summary: 's', changes: [],
  });
  assert.equal(p.committedAt, '2026-12-01T10:15:30.000Z');
  assert.deepEqual(Object.keys(p), ['repo', 'branch', 'commitSha', 'committedAt', 'summary', 'changes']);
  assert.throws(() => buildPayload({ repo: 'r', branch: 'b', commitSha: 'zz', committedAt: 'x', summary: 's', changes: [] }), UserError);
  assert.throws(() => normalizeCommittedAt('nope'), UserError);
});

import { checkPrText } from '../lib.mjs';
test('PR text: title marker plus body form the summary', () => {
  const r = checkPrText('DOCS-NOTIFY: Short title', 'More detail');
  assert.equal(r.summary, 'Short title\n\nMore detail');
  assert.equal(checkPrText('Fix typo', 'DOCS-NOTIFY: in body').status, 'none');
  assert.equal(checkPrText('DOCS-NOTIFY:', null).status, 'error');
  assert.equal(checkPrText('DOCS-NOTIFY: x', 'y'.repeat(2000)).status, 'error');
});
