# Docs Change Notifier

A portfolio prototype that turns merged changes to developer documentation into subscriber digests. Writers merge markdown docs to GitHub, a GitHub Action posts the change set to an Apex REST endpoint in a Salesforce Developer Org, and a scheduled Apex job builds per-subscriber digests by cadence (daily, weekly, monthly). All data is fictional ("Acme Payments" and its "Acme Payments API"). No real emails are sent; digests are stored as log records.

```mermaid
flowchart LR
  A[Writer merges docs PR<br/>squash, DOCS-NOTIFY: summary] --> B[GitHub Action on main]
  B -->|POST /docchanges| C[Apex REST endpoint]
  C --> D[(Doc_Change_Batch__c<br/>Doc_Change__c)]
  E[Scheduled Apex job] --> D
  F[(Partner_Subscription__c)] --> E
  E --> G[(Digest_Run__c<br/>Digest_Log__c with HTML)]
```

## Status

| Phase | Scope | Status |
|-------|-------|--------|
| 0 | Scaffolding, CLAUDE.md, findings log | Done |
| 1 | Sample content + Salesforce objects | Deployed |
| 2 | Apex REST ingest | Deployed, tests passing |
| 3 | GitHub Action | Done, tested end-to-end (setup: [docs/github-setup.md](docs/github-setup.md)) |
| 4 | Subscriptions + digest job | Deployed, tests passing (demo: [docs/digest-demo.md](docs/digest-demo.md)) |
| 5 | Write-up | Done |

## How it works

- **GitHub Action** (`.github/workflows/notify.yml`): on a push to `main` that touches `content/**`, it reads the squash commit message. If it starts with `DOCS-NOTIFY:`, `scripts/notify/build-payload.mjs` builds the payload (changed pages, sections, URLs) and the job posts it to the org. No marker, no notification. A `pr-check` workflow validates the PR title before merge. Setup steps: [docs/github-setup.md](docs/github-setup.md).

- **Digest job** (`DigestJob`, `DigestBatch`): scheduled Daily, Weekly (Monday) and Monthly (day 1) at 13:00 UTC. It builds one digest per due subscription from the changes since its last send, stores the HTML in `Digest_Log__c` and never sends email (`LogOnlyDigestSender`). A trigger on `Partner_Subscription__c` manages activation dates and validation.

## What this prototype shows

End to end, a writer squash-merges a docs change with a `DOCS-NOTIFY:` summary. A GitHub Action posts the change set to an Apex REST endpoint (idempotent by `repo:sha`, with validation and 201, 200 or 4xx responses). Scheduled digest batches (daily, weekly, monthly) build one digest per subscriber and store it in `Digest_Log__c` with the rendered HTML. No real email is sent.

- 60 Apex tests passing
- 3 scheduled digest jobs
- 37 findings logged (F-01 to F-37) in [docs/FINDINGS.md](docs/FINDINGS.md)

**Try it**
- Connect GitHub to a Developer Org: [docs/github-setup.md](docs/github-setup.md)
- Run and inspect a digest: [docs/digest-demo.md](docs/digest-demo.md)
- Test cases to run by hand: [docs/manual-testing.md](docs/manual-testing.md)

**What building it taught me as a PO**
- F-18: one bad page rejects the whole merge, and the merge is already live on `main`. Requirement: decide partial accept vs all-or-nothing, who is told about a rejection, and how to re-send.
- F-27: a merge went live but the notify job crashed, so nobody was notified and the only signal was a red run. Requirement: alert the docs owner on failure, name an owner for replays, and pin and check the toolchain.
- F-34: adding a section or changing cadence keeps the last-sent date, so the next digest can look back up to a month. Requirement: define a maximum look-back and warn the subscriber in the preference center.
- F-29: scheduled jobs run in the scheduling user's time zone, not UTC. Requirement: define the time zone digests are sent in and how it behaves across daylight saving.
- F-06: anyone who can merge to docs can trigger emails to every subscriber. Requirement: an approval step and reviewer ownership for notifiable merges.

Case study: [Documentation change notifications](https://srojas-git.github.io/portfolio-product/project-docs-notifications.html)

Edge cases and open product questions are tracked in [docs/FINDINGS.md](docs/FINDINGS.md).
