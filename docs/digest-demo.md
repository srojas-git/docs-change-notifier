# Digest demo

All data is fictional (Acme Payments). No email is sent: `LogOnlyDigestSender` only marks the log as Sent, and the rendered HTML is stored on the log.

## Seed and run

```
sf apex run --file scripts/seed/seed.apex --target-org devorg          # idempotent: account, 3 contacts, 3 subscriptions
sf apex run --file scripts/seed/run-digest-demo.apex --target-org devorg
```

`run-digest-demo.apex` moves Dana (Daily) and Lee (Weekly) back 8 days and runs `DigestBatch('Daily', now)` and `DigestBatch('Weekly', now)`. Wait a few seconds, then check:

```
sf data query --target-org devorg -q "SELECT Name, Subscription__r.Name, Status__c, Subject__c, Change_Count__c FROM Digest_Log__c ORDER BY Name"
```

Re-running the demo is safe: each run uses a new `windowEnd` (the current minute), so it creates new logs for any changes still inside the 8 day window. Running it twice in the same minute reuses the same idempotency key and creates no duplicate. Sam (Monthly) is inactive, so he never gets a digest.

## View the digest HTML

Option 1: open a Digest Log record, copy the `HTML Preview` field into a local `digest.html` file, and open it in a browser.

Option 2: print it to the debug log (Developer Console, or `sf apex run`):

```apex
Digest_Log__c log = [SELECT Html_Preview__c FROM Digest_Log__c WHERE Subscription__r.Contact__r.Email = 'dana.rivera@example.com' ORDER BY CreatedDate DESC LIMIT 1];
System.debug(log.Html_Preview__c);
```

## Schedules

`sf apex run --file scripts/seed/schedule-jobs.apex --target-org devorg` runs `DigestJob.scheduleAll()`: "Docs Digest - Daily" (every day), "- Weekly" (Monday), "- Monthly" (day 1), all at 13:00 UTC. Cron runs in the scheduling user's time zone, so the expression is converted from 13:00 UTC; re-run after a daylight saving change.

Check: `SELECT CronJobDetail.Name, NextFireTime FROM CronTrigger WHERE CronJobDetail.Name LIKE 'Docs Digest%'`

Unschedule:

```apex
for (CronTrigger ct : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name LIKE 'Docs Digest%']) { System.abortJob(ct.Id); }
```
