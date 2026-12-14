# GitHub setup (Phase 3)

Step by step, GitHub web UI only. Replace `<repo>` with your repository name. All content is fictional.

## 1. Add the remote and push

Run in your terminal, in the project folder:

```bash
git remote add origin https://github.com/srojas-git/<repo>.git
git branch -M main
git push -u origin main
```

Create the empty repository on GitHub first (do not add starter files). A public repo is fine: fork PRs never receive secrets (see F-26 in FINDINGS).

## 2. Repository settings (Settings > General > Pull Requests)

- Uncheck **Allow merge commits** and **Allow rebase merging**. Keep only **Allow squash merging**.
- Under squash merging, set **Default commit message** to **Pull request title and description**.
- Optional: check **Automatically delete head branches**.

## 3. Create the environment `docs-notify`

Settings > Environments > **New environment** > name `docs-notify`.

- **Deployment branches and tags**: choose **Selected branches and tags**, add `main` only.
- **Required reviewers** (optional): add yourself. Every run then waits for your approval before the job (and its secret) starts. This is the human approval step from F-06.

## 4. Create the environment secret `SFDX_AUTH_URL`

In your terminal, copy the auth URL straight to the clipboard (it is never shown on screen):

```bash
sf org display --target-org devorg --verbose --json | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>process.stdout.write(JSON.parse(s).result.sfdxAuthUrl))" | pbcopy
```

In GitHub: Settings > Environments > `docs-notify` > **Add environment secret** > name `SFDX_AUTH_URL`, paste the value, save. Then clear the clipboard:

```bash
pbcopy < /dev/null
```

Warnings:
- The auth URL contains a refresh token: it grants full access to the org as that user. Treat it like a password. Never paste it in chat, files or issues.
- If it leaks: run `sf org logout --target-org devorg`, log in again (`sf org login web`), and replace the secret.
- Production would use a dedicated integration user with a least-privilege permission set and the JWT bearer flow (F-10).

## 5. Protect `main` (Settings > Rules > Rulesets > New branch ruleset)

- Target: default branch (`main`). Enforcement: Active.
- **Require a pull request before merging**. Allowed merge methods: Squash only.
- **Require status checks to pass**: add `pr-check` (the job in the "PR check" workflow; it appears in the list after it has run once).
- **Require review from Code Owners**: as the only owner you cannot approve your own PR. For a solo portfolio leave this off, or add yourself to the ruleset bypass list. With a team, turn it on (CODEOWNERS is in `.github/CODEOWNERS`).
- Block force pushes (on by default in rulesets).

## 6. End-to-end test

1. Create a branch, edit `content/guides/getting-started.md` (any small change), push, open a PR.
2. Title the PR `DOCS-NOTIFY: Clarified the getting started steps.` Wait for the `pr-check` job to pass (step summary shows the change counts).
3. Click **Squash and merge**. Check that the commit message box starts with `DOCS-NOTIFY:` (see F-25 if you edit it).
4. Open the Actions tab > "Notify doc changes". Approve the deployment if you set a required reviewer. The job should end with HTTP status 201.
5. In the org (Docs Notifier app), open **Doc Change Batches**: one new batch with your summary and 1 change.
6. Second test: a PR whose title has no marker (for example `Fix typo`). Merge it. The workflow runs and prints "No DOCS-NOTIFY marker; nothing to notify." No batch is created.
7. Duplicate test: open the first successful run and click **Re-run all jobs**. The job should end with HTTP status 200 (duplicate) and no new batch.
8. Dry run: Actions > "Notify doc changes" > **Run workflow**, keep `dry_run` checked. It prints the payload for the last commit and never calls the org.

## 7. Replaying a failed notification
Use this when the notify job failed after a merge (docs are live, subscribers were not notified).
1. Fix the cause (for example the toolchain or the secret).
2. Go to **Actions > Notify doc changes > Run workflow**, branch `main`.
3. Set `sha` to the merge commit SHA (7-40 hex chars; empty means HEAD), and **uncheck** `dry_run`.
4. Click **Run workflow**, then approve the `docs-notify` environment deployment.

Tip: run once with `dry_run` checked to preview the payload. The sha must be an ancestor of `main`. Replays are safe: the key `repo:sha` makes an already ingested commit return 200 (duplicate).
