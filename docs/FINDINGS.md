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
