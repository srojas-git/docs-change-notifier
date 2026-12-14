# CLAUDE.md

## What it is
A portfolio prototype: markdown developer docs in GitHub trigger a GitHub Action on merge to `main`, which calls an Apex REST endpoint in a Salesforce Developer Org. Changes are stored in custom objects, and a scheduled Apex job builds per-subscriber digests by cadence (daily/weekly/monthly). Digests are stored as log records with rendered HTML. No real emails are sent. Fictional company: "Acme Payments", fictional product: "Acme Payments API".

## Repo layout
- `content/<section>/*.md`: fictional docs pages (created in Phase 1). Sections: `api-reference`, `guides`, `tutorials`. The section is derived from the first folder under `content/`.
- `docs/`: project notes (`FINDINGS.md`, decisions). NOT watched by the Action.
- `force-app/`: Salesforce DX project (Phase 1).
- `.github/workflows/`: GitHub Action (Phase 3).
- `scripts/`: helper scripts.

## Decisions
- **Notifiable marker**: the squash-merge commit message must START with the exact, case-sensitive prefix `DOCS-NOTIFY:` followed by the writer's hand-written summary. No marker = no notification. One summary per merge, shared by all changed pages. Merge strategy: squash only.
- **Endpoint**: Apex `@RestResource(urlMapping='/docchanges/*')`. POST payload: `{repo, branch, commitSha, committedAt, summary, changes:[{path, section, title, url, changeType (added|updated|removed)}]}`.
- **Idempotency**: key `repo:sha` (external id, upsert). All-or-nothing transaction.
- **Responses**: 201 created, 200 duplicate (no changes), 400 invalid payload / empty changes / missing summary, 413 too many changes (cap 200), 422 unknown section or invalid URL (https + allowlisted host only), 403 missing custom permission. Never log full payloads.
- **Objects (Phase 1)**: `Doc_Change_Batch__c` (one per commit; `Unique_Key__c` external id `repo:sha`), `Doc_Change__c` (child, master-detail), `Partner_Subscription__c` (contact, active flag, sections multiselect, follow-all flag, cadence, last sent, next send, activated/deactivated dates), `Digest_Run__c` (one per job run: counters, status), `Digest_Log__c` (one per subscriber per run: status Pending/Sent/Failed, window, change ids, rendered HTML preview, idempotency key `subscriptionId:windowEnd`).
- **Subscription rules**: turning off = inactive (never delete, keep preferences). Every inactive->active transition resets last-sent to now (only changes since activation). Changing sections/cadence does NOT reset last-sent (catch-up). Never create empty digests. Follow-all includes future sections.
- **Digest**: subject by cadence with singular/plural ("Developer docs updates: 1 change this week" / "3 changes today"). One card per change (section, title, summary, link). HTML-escape all writer content.
- **AI-suggested summaries**: out of MVP; optional future phase, only as suggestions, the writer decides.
- **Auth (prototype)**: SFDX auth URL stored as GitHub secret `SFDX_AUTH_URL`. Production would use a dedicated integration user + JWT bearer flow with a least-privilege permission set.
- **Security**: CODEOWNERS on `content/`, branch protection, protected GitHub environment for the notify job.

## Rules
- All data is fictional. Never use real company, product, people, ticket keys or internal system names. Before each commit run `scripts/sanitize-check.sh`.
- Never write secrets in files or chat; auth only via GitHub Secrets or the local `sf` CLI store.
- Before any big change: propose a plan and wait for approval. One commit per phase.
- Apex: one test class per class; run tests before declaring done; aim for >=85% coverage.
- Every edge case or decision discovered goes to `docs/FINDINGS.md` (what happened, decision, product requirement to write/clarify).

## Useful commands
- Deploy: `sf project deploy start --target-org devorg`
- Test: `sf apex run test --target-org devorg --result-format human --code-coverage --wait 10`
- Sanitize check: `scripts/sanitize-check.sh`
