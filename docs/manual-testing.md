# Manual testing of the ingest endpoint

Endpoint: `POST {instanceUrl}/services/apexrest/docchanges/` (fictional "Acme Payments" data only).

## 1. Get the instance URL and token without exposing them

Both values come from the local `sf` CLI store. Copy each one straight to the clipboard; do not print them in the terminal, paste them in chat, or write them in a file.

Instance URL:

```bash
sf org display --target-org devorg --json | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>process.stdout.write(JSON.parse(s).result.instanceUrl))" | pbcopy
```

Access token:

```bash
sf org display --target-org devorg --json | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>process.stdout.write(JSON.parse(s).result.accessToken))" | pbcopy
```

Rules:
- In Insomnia create an environment (use a **private** environment, not synced, not exported) with two variables: `instanceUrl` and `token`. Paste each value right after copying it.
- Never commit, share, screenshot or export the environment. Do not paste the token into the request body or URL.
- The token is a session token and expires. When you get `401 INVALID_SESSION_ID`, run `sf org display --target-org devorg` once (it refreshes the session) and copy the token again.

## 2. Request setup in Insomnia

- Method and URL: `POST {{ instanceUrl }}/services/apexrest/docchanges/`
- Header `Authorization`: `Bearer {{ token }}`
- Header `Content-Type`: `application/json`
- Body (JSON): paste the content of one file from `scripts/samples/`.

The calling user needs the custom permission `Docs_Ingest_Api` (permission sets `Docs_Ingest_Integration` or `Docs_Notifier_Admin`). Without it the endpoint returns 403.

## 3. Test cases

| # | Body | Expected | What to check in the org (Docs Notifier app) |
|---|------|----------|-----------------------------------------------|
| 1 | `valid.json` | 201 `{"status":"created","batchKey":"acme/payments-docs:0123...","changeCount":2}` | Tab Doc Change Batches: one batch, Change Count 2, Received At set. Tab Doc Changes: 2 rows, both with the batch summary. |
| 2 | `valid.json` again | 200 `{"status":"duplicate"}` | Still 1 batch and 2 changes. |
| 3 | `unknown-section.json` | 422, `errors` plus `validSections` | No new records. |
| 4 | `invalid-url.json` | 422 | No new records. |
| 5 | `missing-summary.json` | 400 `summary is required.` | No new records. |
| 6 | `valid.json` with `"changes": []` | 400 | No new records. |
| 7 | `valid.json` with `commitSha` set to `abc` | 400 | No new records. |
| 8 | Body `{not json` | 400 `Malformed JSON.` | No new records. |
| 9 | `valid.json` with 201 entries in `changes` (distinct paths) | 413 | No new records. |
| 10 | Any body, token of a user without `Docs_Ingest_Api` | 403 | No new records. |
| 11 | `valid.json` with the same `path` twice in `changes` | 400 | No new records. |

Variants worth trying for case 4: `http://` scheme, another host, `javascript:alert(1)`, `https://user:pw@docs.example.com/x`, `https://docs.example.com.evil.io/x`.

To generate the 201-change body for case 9 (prints to a file, no secrets involved):

```bash
node -e "const c=[...Array(201)].map((_,i)=>({path:'content/guides/p'+i+'.md',section:'guides',title:'Page '+i,url:'https://docs.example.com/guides/p'+i,changeType:'updated'}));console.log(JSON.stringify({repo:'acme/payments-docs',branch:'main',commitSha:'4444444444444444444444444444444444444444',committedAt:'2026-12-01T10:15:30Z',summary:'Bulk test',changes:c}))" > scripts/samples/too-many.json
```

`scripts/samples/too-many.json` is generated on demand; delete it afterwards.

## 4. sf CLI alternative

No token handling needed; the CLI uses its own stored session. Note the `@` before the file name.

```bash
sf api request rest /services/apexrest/docchanges/ --method POST --body @scripts/samples/valid.json --header "Content-Type: application/json" --include --target-org devorg
```

`--include` prints the HTTP status line. Run it for each file in `scripts/samples/`.

## 5. Cleanup

Deleting a batch also deletes its changes (master-detail). In the app: open the batch in the Doc Change Batches tab and delete it. Or run anonymous Apex (Developer Console, or `sf apex run --file cleanup.apex --target-org devorg`):

```apex
delete [SELECT Id FROM Doc_Change_Batch__c WHERE Unique_Key__c = 'acme/payments-docs:0123456789abcdef0123456789abcdef01234567'];
```

Replace the key with the one returned as `batchKey`. Prefer an exact key over a wildcard so real prototype data is never removed.
