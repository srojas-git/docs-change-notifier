# Findings

Each entry records an edge case or decision found while building the prototype: what happened or where sources conflict, what the prototype decided, and what a real product would need to write or clarify.

## F-01 Summary granularity
**What happened / Source conflict:** Source docs disagree: one summary per merge versus one summary per change.
**Decision for the prototype:** One summary per merge, shared by all changed pages in that merge.
**Product requirement to write or clarify:** Define the granularity, and what the digest card shows when a merge touches many pages.

## F-02 Marker location
**What happened / Source conflict:** The design puts the marker in the commit message; earlier notes put it in the PR description.
**Decision for the prototype:** Squash-merge only, so the PR title/body become the commit message. The Action reads the commit message.
**Product requirement to write or clarify:** Define the exact marker syntax, case sensitivity and location, and how squash merges are enforced.

## F-03 Section mapping
**What happened / Source conflict:** The source design has the producer send the section; the prototype derives it from the file path.
**Decision for the prototype:** Section = first folder under `content/`. Unknown sections are rejected (422).
**Product requirement to write or clarify:** Who owns section mapping, and how new sections are registered before publishing.

## F-04 Rendered email preview
**What happened / Source conflict:** The design does not store the rendered email body. Because no emails are sent here, the prototype needs something to inspect.
**Decision for the prototype:** Store rendered HTML in `Digest_Log__c`.
**Product requirement to write or clarify:** Retention and storage decision for sent content.

## F-05 AI-generated summaries
**What happened / Source conflict:** Not in source scope; a writer-authored summary is mandatory.
**Decision for the prototype:** Optional future phase, suggestion only; the writer decides.
**Product requirement to write or clarify:** Whether suggestions are wanted at all, and who is accountable for the final text.

## F-06 Write access equals send authority
**What happened / Source conflict:** Anyone who can merge to docs can trigger branded emails to all subscribers.
**Decision for the prototype:** CODEOWNERS on `content/`, branch protection, protected environment for the notify job, URL allowlist, HTML escaping.
**Product requirement to write or clarify:** An approval step and reviewer ownership for notifiable merges.

## F-07 Test-environment merges
**What happened / Source conflict:** No policy on whether merges in a test/UAT environment are ingested.
**Decision for the prototype:** Only `main` of the single repo is ingested.
**Product requirement to write or clarify:** Define per-environment behavior.

## F-08 Long digests after catch-up
**What happened / Source conflict:** After a monthly cadence or a cadence change, a digest can contain many changes. No cap or truncation is defined, and mail clients clip large emails.
**Decision for the prototype:** No cap yet; logged as a known risk.
**Product requirement to write or clarify:** Maximum cards, grouping by section, and a "view all" link.

## F-09 Role and account changes
**What happened / Source conflict:** A contact may have different roles in different accounts. Demotion to a view-only role should deactivate the subscription; restoration should reactivate it with last-sent reset.
**Decision for the prototype:** Subscription active flag is managed directly; role evaluation is out of scope.
**Product requirement to write or clarify:** Confirm the behavior and specify per-account evaluation.

## F-10 Prototype auth shortcut
**What happened / Source conflict:** The prototype authenticates the Action with an SFDX auth URL stored as a GitHub secret (`SFDX_AUTH_URL`).
**Decision for the prototype:** Accept this shortcut for a fictional dev org only.
**Product requirement to write or clarify:** Production needs a dedicated integration user, JWT bearer flow, a least-privilege permission set, and a named owner for certificate rotation.

## F-11 Picklist values match section keys
**What happened / Source conflict:** Section keys are folder names with hyphens (`api-reference`), while Salesforce API names for fields cannot contain hyphens. Picklist value full names are less strict.
**Decision for the prototype:** Global Value Set `Doc_Section` uses the folder names as value API names (`api-reference`, `guides`, `tutorials`), so the path key maps 1:1 with no translation. `config/sections.json` also carries a `picklistValue` map as a safety net in case deploy rejects hyphens (then switch to `api_reference` and update only that map).
**Product requirement to write or clarify:** Who owns the section list, and the rule that a new section requires a folder, a picklist value and a label before publishing.

## F-12 Summary length limits
**What happened / Source conflict:** Writer summaries have no stated size limit; long text fields need one.
**Decision for the prototype:** `Summary__c` is a 2000-character long text area on batch and change. Apex will reject longer summaries with 400 rather than truncate. The summary is copied to each change so digest cards need no join.
**Product requirement to write or clarify:** The maximum summary length, and whether it is enforced in the Action (fail fast) or the endpoint.

## F-13 Sections multiselect versus Follow All
**What happened / Source conflict:** A subscription can have both a section list and a Follow All flag; their combination is not defined.
**Decision for the prototype:** Follow All wins: when checked, `Sections__c` is ignored but kept, so unchecking restores the previous choice. Future sections are included automatically only when Follow All is checked.
**Product requirement to write or clarify:** Whether an empty section list with Follow All unchecked is valid (prototype: active but never matches, so no digest) and what the preference center shows.

## F-14 Roll-up count and master-detail coupling
**What happened / Source conflict:** A roll-up `Change_Count__c` needs a master-detail from `Doc_Change__c` to the batch. That makes changes inherit batch sharing, cascade-delete with the batch, and forbids a reparent.
**Decision for the prototype:** Accept the coupling. Batch OWD is ReadWrite; Doc_Change is ControlledByParent. Subscriptions, runs and logs are Private.
**Product requirement to write or clarify:** Retention and deletion rules for batches and their changes, and whether deleting a batch should be allowed.

## F-15 Indexing of Received At
**What happened / Source conflict:** The window query filters changes by `Received_At__c`, but custom fields cannot be indexed through metadata (only external ID and unique fields are indexed automatically).
**Decision for the prototype:** No index; volume is tiny. The built-in `CreatedDate` is already indexed and could be used if needed.
**Product requirement to write or clarify:** Expected volume, and the query/index plan if it grows.

## F-16 Required fields and permission sets
**What happened / Source conflict:** Required fields, master-detail fields and the AutoNumber name cannot appear in permission set field permissions; roll-up fields can only be read.
**Decision for the prototype:** Required: Unique_Key__c, Repo__c, Commit_Sha__c, Section__c, Path__c, Change_Type__c, Contact__c. Both permission sets omit them. The integration set has no access to subscriptions, runs or logs.
**Product requirement to write or clarify:** Which fields are truly mandatory for a producer, aligned to the 400/422 validation rules.

## F-17 Order of validation and error precedence
**What happened / Source conflict:** A payload can break several rules at once (for example empty summary and unknown section). The source rules list status codes without an order.
**Decision for the prototype:** Fixed order: 403 permission, 400 envelope (required fields, sha, date, summary, empty changes), 413 size (checked before per-change inspection so a huge payload is rejected cheaply), 400 per-change shape, 422 section/URL, then idempotency, then insert. Within one phase all errors are returned together (max 20, paths like `changes[3].url`, values never echoed).
**Product requirement to write or clarify:** The documented precedence of error codes so the Action can map them to clear writer messages.

## F-18 Whole-batch rejection and writer experience
**What happened / Source conflict:** One bad page (unknown section, bad URL) rejects the whole merge, so no subscriber hears about any page in it.
**Decision for the prototype:** Reject the whole batch (all-or-nothing). The 422 response lists every offending change index and the valid sections so the writer can fix and re-run. A rejected merge is already on `main`, so the fix needs a new merge or a manual re-run of the Action.
**Product requirement to write or clarify:** Whether a partial accept is acceptable, who is told about a rejected batch (PR comment, workflow failure, chat), and the re-send path since the original commit SHA cannot be reused after a fix commit.

## F-19 Duplicate detection when a merge is re-run
**What happened / Source conflict:** Re-running the Action for the same squash commit sends the same `repo:sha`. A re-run could also come with a corrected summary.
**Decision for the prototype:** Key is `repo:lowercase(sha)`. Any repeat returns 200 duplicate and changes nothing, even if the summary or the changes differ; the first delivery wins. A concurrent delivery that hits the unique index is also treated as duplicate.
**Product requirement to write or clarify:** Whether a writer can correct a summary after the first delivery (edit vs. new notification) and who may do it.

## F-20 Same page twice in one payload
**What happened / Source conflict:** A payload could list the same path twice (for example added then updated), which would create two cards for one page in a digest.
**Decision for the prototype:** Reject with 400. The producer must send one entry per path per merge (a squash merge has one net change per file anyway).
**Product requirement to write or clarify:** Confirm one entry per page per merge, and how renames (remove plus add) are represented.

## F-21 Section, URL and text normalization
**What happened / Source conflict:** Edge inputs: uppercase hex in the SHA, surrounding whitespace, mixed-case host, URL with port or query string.
**Decision for the prototype:** SHA lowercased for the key; text fields trimmed; host compared case-insensitively and must equal `docs.example.com` exactly (any port, userinfo, backslash or whitespace is rejected); query and fragment allowed; URL max 255. Section list comes from the picklist describe, so a new section only needs the picklist value.
**Product requirement to write or clarify:** The canonical URL rules (ports, trailing slashes, query strings, localized hosts).

## F-22 Renamed or moved pages
**What happened / Source conflict:** `git diff -M` reports a moved page as a rename (R). The endpoint only knows added, updated, removed.
**Decision for the prototype:** A rename is sent as one `removed` (old path, old title and URL read from the previous revision) plus one `added` (new path). A subscriber sees that the old link is gone and a new one exists, even across sections. A rename with edits is still removed + added.
**Product requirement to write or clarify:** Whether a move should be a distinct "moved" change with redirects, and how it appears in the digest.

## F-23 Marker with no content changes
**What happened / Source conflict:** A squash commit can carry `DOCS-NOTIFY:` while changing only non-content files (the workflow only triggers on `content/**`, but a commit may touch only images or `.gitkeep`).
**Decision for the prototype:** The Action prints a warning, sends nothing and succeeds.
**Product requirement to write or clarify:** Whether this should be an error visible to the writer, and whether images or assets can be notifiable.

## F-24 Multiple commits in one push (non-squash merges)
**What happened / Source conflict:** A push with several commits (merge commit or rebase merge) diffs `before..after` as one change set, but there is only one commit message to read.
**Decision for the prototype:** The summary is read from the message of the last commit (`after`) only; the change set covers the whole push. Expected flow is one squash commit per merge, enforced by repository settings and documented in docs/github-setup.md. Earlier commits carrying a marker are ignored.
**Product requirement to write or clarify:** What happens if squash-only is not enforced, and whether the marker should be searched across all commits of a push.

## F-25 PR title marker versus edited squash message
**What happened / Source conflict:** The PR check validates the PR title and body, but at merge time GitHub lets the writer edit the squash message. Also the default squash message appends ` (#123)` to the title, so it becomes part of the summary.
**Decision for the prototype:** The PR check is advisory (it validates what the message will be by default). The Action validates the real commit message again and fails on a blank or too long summary. The ` (#123)` suffix stays in the summary (known wart).
**Product requirement to write or clarify:** Whether the summary should be stripped of the PR number and whether the final message should be re-validated before merge (merge queue or required check on the commit).

## F-26 Public repository and fork PRs
**What happened / Source conflict:** In a public repo anyone can open a fork PR.
**Decision for the prototype:** Fork PRs never receive secrets or environment access, and `pr-check` uses no secrets and read-only permissions. PR title and body are untrusted: they only reach scripts through environment variables, never through `${{ }}` interpolation in `run:`. Only merges to `main` reach the protected environment.
**Product requirement to write or clarify:** Who may open PRs (internal only vs external contributors) and whether external edits to notifiable content need an extra review.

## F-27 CI failure after merge
**What happened / Source conflict:** The merge publishes the docs first; the notification runs afterwards. This happened for real: after a merge, the notify job crashed in the `sf` step (Salesforce CLI incompatible with the runner's Node 20; see Build notes). The docs went live without any notification, and the only signal was a red run in the Actions tab.
**Decision for the prototype:** The job fails and the step summary says docs are live but subscribers were not notified. Replay path: run the **Notify doc changes** workflow manually (`workflow_dispatch`) with `sha` = the merge commit and `dry_run` unchecked; the sha must be an ancestor of `origin/main`. The key `repo:sha` makes replays safe (a duplicate returns 200). Re-run all jobs also works when the cause was transient. A 4xx caused by the payload cannot be fixed by replaying; it needs a new commit. Toolchain is now pinned (Node 22, `SF_CLI_VERSION` in the workflow) to avoid silent drift.
**Replay UX:** the first replay ran with the default dry_run=true, finished green, and nothing was sent, so it looked like a success. A replay must state clearly whether a notification was sent (dry-run notice and "Not sent (dry run)" in the summary).
**Product requirement to write or clarify:** Alert the docs owner (email, chat) when a notification fails, since docs are already live; who owns replays; whether a payload-rejected merge needs a manual notification path; and a policy for pinning and periodically updating the toolchain (CLI and runtime) with a check that catches breakage before a real merge.

## F-28 Slug source and missing slug
**What happened / Source conflict:** The URL is `baseUrl/section/slug`, but a page may lack a `slug` in its front matter. A missing `title` cannot be guessed.
**Decision for the prototype:** Missing title fails the Action (exit 1, nothing sent). Missing slug falls back to the file name without `.md`. Slugs may only contain letters, digits, dot, underscore, tilde and hyphen.
**Product requirement to write or clarify:** Required front matter fields and who validates them before merge.

## Build notes
- Node 20 crashes current `sf` CLI (`webidl.util.markAsUncloneable is not a function` in the bundled undici); `@salesforce/cli@2` also resolved to an old 2.146.3. Workflows now use Node 22 and pin `@salesforce/cli@2.161.16` via `SF_CLI_VERSION`; autoupdate warnings, release notes and telemetry are disabled by env vars.
- Stdin-based login failed in CI: `--sfdx-url-stdin` is declared as a value flag (`-u=<value>`) and swallowed `--alias`, so `ci` became a stray argument ("Unexpected argument: ci"). Switched to a temp file (`umask 077`, `--sfdx-url-file`) deleted right after login.
- `sf api request rest --include` prints the HTTP status line and headers before the body; the workflow parses the status and prints only the body.
- The cleanup step deletes local CLI auth files instead of running `sf org logout`, which may revoke the refresh token shared with the secret.
- Secrets are masked automatically in logs; `::add-mask::` cannot protect the auth URL before it is read, so it is passed only through an env var and written to a 077 temp file removed right after login.
- Git diff uses `-z` so paths with spaces parse correctly; the first push (before = 40 zeros) is diffed against the empty tree.
- The sandbox cannot create a `.git`, so notify tests inject file contents instead of calling git; the git calls in `build-payload.mjs` are only covered by the dry-run workflow.
- `sf api request rest --body` needs the `@` prefix to read a file; without it the file name is sent as the body and the endpoint answers 400 malformed JSON.
- `end` is a reserved word in Apex and cannot be a variable name.
- Test users need a profile name that exists in the org; the minimal profile is named "Minimum Access - Salesforce" and a restricted time zone value such as `America/Los_Angeles` (UTC is rejected in this org).
- Test seams (`simulateRace`, `simulateDmlFailure`) in the service are `@TestVisible` statics so the race (DUPLICATE_VALUE) and 500 rollback branches can be covered.
- Coverage: DocChangeIngestService and DocChangesResource both 100%; 23 tests pass.
- Sandbox note: the Python-based edit helper failed in the sandbox, so permission set XML was edited with perl.
- Node 22 `--test` needs a file glob, not a directory (`node --test scripts/notify/test/` fails on CI with "Cannot find module"); local Node was newer so it passed locally. Pin local Node to the CI version via `.nvmrc` (`22`) at repo root.
