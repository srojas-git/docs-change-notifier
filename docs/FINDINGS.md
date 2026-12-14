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
