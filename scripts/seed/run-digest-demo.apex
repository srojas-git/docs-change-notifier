// Demo: moves the Daily and Weekly demo subscriptions into the past so existing
// Doc_Change__c records fall into the window, then runs the digest batches now.
// Run: sf apex run --file scripts/seed/run-digest-demo.apex --target-org devorg
// Prerequisite: scripts/seed/seed.apex. Re-running creates new logs only for new windows.
List<Partner_Subscription__c> subs = [
    SELECT Id, Cadence__c FROM Partner_Subscription__c
    WHERE Active__c = true AND Contact__r.Email IN ('dana.rivera@example.com', 'lee.okafor@example.com')];
Datetime now = Datetime.now();
for (Partner_Subscription__c s : subs) {
    s.Last_Sent_At__c = now.addDays(-8);
    s.Next_Send_At__c = now.addMinutes(-1);
}
update subs;

Datetime windowEnd = Datetime.newInstanceGmt(now.yearGmt(), now.monthGmt(), now.dayGmt(), now.hourGmt(), now.minuteGmt(), 0);
Database.executeBatch(new DigestBatch('Daily', windowEnd), 50);
Database.executeBatch(new DigestBatch('Weekly', windowEnd), 50);
System.debug('Digest batches queued with windowEnd ' + windowEnd);
