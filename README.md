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
| 5 | (Optional) AI-suggested summary | Pending |
| 6 | Write-up | Pending |

## How it works

- **GitHub Action** (`.github/workflows/notify.yml`): on a push to `main` that touches `content/**`, it reads the squash commit message. If it starts with `DOCS-NOTIFY:`, `scripts/notify/build-payload.mjs` builds the payload (changed pages, sections, URLs) and the job posts it to the org. No marker, no notification. A `pr-check` workflow validates the PR title before merge. Setup steps: [docs/github-setup.md](docs/github-setup.md).

- **Digest job** (`DigestJob`, `DigestBatch`): scheduled Daily, Weekly (Monday) and Monthly (day 1) at 13:00 UTC. It builds one digest per due subscription from the changes since its last send, stores the HTML in `Digest_Log__c` and never sends email (`LogOnlyDigestSender`). A trigger on `Partner_Subscription__c` manages activation dates and validation.

Edge cases and open product questions are tracked in [docs/FINDINGS.md](docs/FINDINGS.md).
