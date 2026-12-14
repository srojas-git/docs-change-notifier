@IsTest
private class DigestBatchTest {

    private class FailingSender implements DigestSender {
        public void send(String recipientEmail, String subject, String htmlBody) {
            throw new CalloutException('provider down');
        }
    }

    private static Contact contact;
    private static Doc_Change_Batch__c batch;
    private static Datetime windowEnd = Datetime.newInstanceGmt(
        Datetime.now().yearGmt(), Datetime.now().monthGmt(), Datetime.now().dayGmt(),
        Datetime.now().hourGmt(), Datetime.now().minuteGmt(), 0).addMinutes(1);

    private static void setup(String email) {
        Account a = new Account(Name = 'Acme Partner Sandbox Co.');
        insert a;
        contact = new Contact(AccountId = a.Id, FirstName = 'Dana', LastName = 'Rivera', Email = email);
        insert contact;
        batch = new Doc_Change_Batch__c(Unique_Key__c = 'acme/payments-docs:abc', Repo__c = 'acme/payments-docs',
            Commit_Sha__c = 'abc', Summary__c = 'Fictional change.');
        insert batch;
    }

    private static Doc_Change__c change(String section, String title, String summary, Datetime receivedAt) {
        return new Doc_Change__c(Batch__c = batch.Id, Path__c = 'content/' + section + '/' + title + '.md',
            Section__c = section, Title__c = title, Summary__c = summary, Change_Type__c = 'updated',
            Url__c = 'https://docs.example.com/' + section + '/' + title, Received_At__c = receivedAt);
    }

    /** Active subscription that is due: last sent 5 days ago, next send in the past. */
    private static Partner_Subscription__c dueSub(String cadence, String sections, Boolean followAll) {
        Partner_Subscription__c s = new Partner_Subscription__c(Contact__c = contact.Id, Active__c = true,
            Cadence__c = cadence, Sections__c = sections, Follow_All__c = followAll);
        insert s;
        s.Last_Sent_At__c = Datetime.now().addDays(-5);
        s.Next_Send_At__c = Datetime.now().addMinutes(-1);
        update s;
        return s;
    }

    private static void makeDue(Partner_Subscription__c s, Datetime last) {
        s.Last_Sent_At__c = last;
        s.Next_Send_At__c = Datetime.now().addMinutes(-1);
        update s;
    }

    private static void runBatch(String cadence) {
        Test.startTest();
        Database.executeBatch(new DigestBatch(cadence, windowEnd), 50);
        Test.stopTest();
    }

    private static Partner_Subscription__c reload(Id id) {
        return [SELECT Last_Sent_At__c, Next_Send_At__c FROM Partner_Subscription__c WHERE Id = :id];
    }

    @IsTest static void subscriberWithNoChangesGetsNoLogAndIsSkipped() {
        setup('dana.rivera@example.com');
        Partner_Subscription__c s = dueSub('Daily', 'api-reference', false);
        Datetime lastBefore = reload(s.Id).Last_Sent_At__c;
        insert change('guides', 'Other', 'Not followed', Datetime.now().addHours(-1));
        runBatch('Daily');
        System.assertEquals(0, [SELECT COUNT() FROM Digest_Log__c]);
        Digest_Run__c run = [SELECT Status__c, Eligible_Count__c, Skipped_Empty_Count__c, Sent_Count__c, Changes_In_Window__c FROM Digest_Run__c];
        System.assertEquals('Completed', run.Status__c);
        System.assertEquals(1, run.Eligible_Count__c);
        System.assertEquals(1, run.Skipped_Empty_Count__c);
        System.assertEquals(0, run.Sent_Count__c);
        System.assertEquals(1, run.Changes_In_Window__c);
        Partner_Subscription__c after = reload(s.Id);
        System.assertEquals(lastBefore, after.Last_Sent_At__c);
        System.assertEquals(DigestSchedule.nextSlot('Daily', windowEnd), after.Next_Send_At__c);
    }

    @IsTest static void changeWithNoSubscribersCreatesNothing() {
        setup('dana.rivera@example.com');
        insert change('guides', 'Orphan', 'Nobody follows', Datetime.now().addHours(-1));
        runBatch('Daily');
        System.assertEquals(0, [SELECT COUNT() FROM Digest_Log__c]);
        Digest_Run__c run = [SELECT Status__c, Eligible_Count__c FROM Digest_Run__c];
        System.assertEquals('Completed', run.Status__c);
        System.assertEquals(0, run.Eligible_Count__c);
    }

    @IsTest static void inactiveWrongCadenceAndNotDueAreIgnored() {
        setup('dana.rivera@example.com');
        insert change('guides', 'Page', 'Summary', Datetime.now().addHours(-1));
        Partner_Subscription__c inactive = new Partner_Subscription__c(Contact__c = contact.Id, Active__c = false,
            Cadence__c = 'Daily', Follow_All__c = true, Last_Sent_At__c = Datetime.now().addDays(-5),
            Next_Send_At__c = Datetime.now().addMinutes(-1));
        insert inactive;
        dueSub('Weekly', null, true);
        Partner_Subscription__c notDue = dueSub('Daily', null, true);
        notDue.Next_Send_At__c = windowEnd.addDays(1);
        update notDue;
        runBatch('Daily');
        System.assertEquals(0, [SELECT COUNT() FROM Digest_Log__c]);
        System.assertEquals(0, [SELECT Eligible_Count__c FROM Digest_Run__c].Eligible_Count__c);
    }

    @IsTest static void reactivationResetsLastSentSoOldChangesAreExcluded() {
        setup('dana.rivera@example.com');
        Partner_Subscription__c s = new Partner_Subscription__c(Contact__c = contact.Id, Active__c = false,
            Cadence__c = 'Daily', Follow_All__c = true);
        insert s;
        Doc_Change__c old = change('guides', 'WhileInactive', 'Arrived while inactive', Datetime.now().addHours(-2));
        Doc_Change__c fresh = change('guides', 'AfterActivation', 'Arrived after activation', Datetime.now().addMinutes(5));
        insert new List<Doc_Change__c>{ old, fresh };
        s.Active__c = true;
        update s;
        s.Next_Send_At__c = Datetime.now().addMinutes(-1);
        update s;
        windowEnd = Datetime.now().addMinutes(30);
        runBatch('Daily');
        Digest_Log__c log = [SELECT Change_Count__c, Change_Ids__c, Status__c FROM Digest_Log__c];
        System.assertEquals(1, log.Change_Count__c);
        System.assert(log.Change_Ids__c.contains(fresh.Id));
        System.assert(!log.Change_Ids__c.contains(old.Id));
    }

    @IsTest static void addingASectionCatchesUpOnOlderChanges() {
        setup('dana.rivera@example.com');
        Partner_Subscription__c s = dueSub('Daily', 'api-reference', false);
        Doc_Change__c api = change('api-reference', 'Api', 'API change', Datetime.now().addDays(-1));
        Doc_Change__c tut = change('tutorials', 'Tut', 'Tutorial change', Datetime.now().addDays(-2));
        insert new List<Doc_Change__c>{ api, tut };
        s.Sections__c = 'api-reference;tutorials';
        update s;
        runBatch('Daily');
        Digest_Log__c log = [SELECT Change_Count__c, Change_Ids__c, Window_Start__c, Window_End__c, Status__c, Idempotency_Key__c, Subject__c FROM Digest_Log__c];
        System.assertEquals(2, log.Change_Count__c);
        System.assertEquals('Developer docs updates: 2 changes today', log.Subject__c);
        System.assertEquals(windowEnd, log.Window_End__c);
        System.assertEquals(s.Id + ':' + windowEnd.getTime(), log.Idempotency_Key__c);
        System.assert(log.Window_Start__c < Datetime.now().addDays(-4));
        List<Object> ids = (List<Object>) JSON.deserializeUntyped(log.Change_Ids__c);
        System.assertEquals(2, ids.size());
    }

    @IsTest static void followAllIncludesEverySectionAndSentAdvancesSchedule() {
        setup('dana.rivera@example.com');
        Partner_Subscription__c s = dueSub('Weekly', null, true);
        insert new List<Doc_Change__c>{
            change('api-reference', 'A', 'a', Datetime.now().addHours(-3)),
            change('guides', 'G', 'g', Datetime.now().addHours(-2)),
            change('tutorials', 'T', 't', Datetime.now().addHours(-1)) };
        runBatch('Weekly');
        Digest_Log__c log = [SELECT Status__c, Change_Count__c, Subject__c, Recipient_Email__c, Run__c FROM Digest_Log__c];
        System.assertEquals('Sent', log.Status__c);
        System.assertEquals(3, log.Change_Count__c);
        System.assertEquals('Developer docs updates: 3 changes this week', log.Subject__c);
        System.assertEquals('dana.rivera@example.com', log.Recipient_Email__c);
        Partner_Subscription__c after = reload(s.Id);
        System.assertEquals(windowEnd, after.Last_Sent_At__c);
        System.assertEquals(DigestSchedule.nextSlot('Weekly', windowEnd), after.Next_Send_At__c);
        Digest_Run__c run = [SELECT Sent_Count__c, Status__c, Finished_At__c FROM Digest_Run__c WHERE Id = :log.Run__c];
        System.assertEquals(1, run.Sent_Count__c);
        System.assertNotEquals(null, run.Finished_At__c);
    }

    @IsTest static void subjectSingularAndPlural() {
        System.assertEquals('Developer docs updates: 1 change today', DigestBatch.buildSubject('Daily', 1));
        System.assertEquals('Developer docs updates: 3 changes today', DigestBatch.buildSubject('Daily', 3));
        System.assertEquals('Developer docs updates: 1 change this week', DigestBatch.buildSubject('Weekly', 1));
        System.assertEquals('Developer docs updates: 7 changes this month', DigestBatch.buildSubject('Monthly', 7));
    }

    @IsTest static void htmlEscapesWriterContentAndHasStructure() {
        setup('dana.rivera@example.com');
        contact.FirstName = null;
        update contact;
        dueSub('Daily', 'guides', false);
        Doc_Change__c c = change('guides', 'Q&A "Tips"', '<script>alert(1)</script> & more', Datetime.now().addHours(-1));
        insert c;
        runBatch('Daily');
        String html = [SELECT Html_Preview__c FROM Digest_Log__c].Html_Preview__c;
        System.assert(!html.contains('<script>'));
        System.assert(html.contains('&lt;script&gt;alert(1)&lt;/script&gt; &amp; more'));
        System.assert(html.contains('Q&amp;A &quot;Tips&quot;'));
        System.assert(html.contains('Hi there,'));
        System.assert(html.contains('View page'));
        System.assert(html.contains('https://docs.example.com/guides/'));
        System.assert(html.contains('Manage preferences'));
        System.assert(html.contains('https://portal.example.com/preferences'));
        System.assert(html.contains('Guides'));
    }

    @IsTest static void removedPageShowsNoLink() {
        setup('dana.rivera@example.com');
        dueSub('Daily', 'guides', false);
        Doc_Change__c c = change('guides', 'Gone', 'Page was retired.', Datetime.now().addHours(-1));
        c.Change_Type__c = 'removed';
        insert c;
        runBatch('Daily');
        String html = [SELECT Html_Preview__c FROM Digest_Log__c].Html_Preview__c;
        System.assert(html.contains('This page was removed.'));
        System.assert(!html.contains('View page'));
    }

    @IsTest static void rerunWithSameWindowEndDoesNotDuplicate() {
        setup('dana.rivera@example.com');
        Partner_Subscription__c s = dueSub('Daily', null, true);
        insert change('guides', 'G', 'g', Datetime.now().addHours(-1));
        runBatch('Daily');
        System.assertEquals(1, [SELECT COUNT() FROM Digest_Log__c]);
        makeDue(s, Datetime.now().addDays(-5)); // simulate a retry of the same window
        DigestBatch again = new DigestBatch('Daily', windowEnd);
        Database.QueryLocatorIterator it = again.start(null).iterator();
        List<Partner_Subscription__c> scope = new List<Partner_Subscription__c>();
        while (it.hasNext()) {
            scope.add((Partner_Subscription__c) it.next());
        }
        System.assertEquals(1, scope.size());
        again.execute(null, scope);
        again.finish(null);
        System.assertEquals(1, [SELECT COUNT() FROM Digest_Log__c]);
        System.assertEquals(2, [SELECT COUNT() FROM Digest_Run__c]);
    }

    @IsTest static void missingEmailFailsAndKeepsLastSent() {
        setup(null);
        Partner_Subscription__c s = dueSub('Daily', null, true);
        Datetime lastBefore = reload(s.Id).Last_Sent_At__c;
        insert change('guides', 'G', 'g', Datetime.now().addHours(-1));
        runBatch('Daily');
        Digest_Log__c log = [SELECT Status__c, Failure_Reason__c, Html_Preview__c FROM Digest_Log__c];
        System.assertEquals('Failed', log.Status__c);
        System.assertEquals('Missing contact email', log.Failure_Reason__c);
        System.assertEquals(lastBefore, reload(s.Id).Last_Sent_At__c);
        System.assertEquals(1, [SELECT Failed_Count__c FROM Digest_Run__c].Failed_Count__c);
    }

    @IsTest static void senderExceptionFailsTheLog() {
        setup('dana.rivera@example.com');
        Partner_Subscription__c s = dueSub('Daily', null, true);
        Datetime lastBefore = reload(s.Id).Last_Sent_At__c;
        insert change('guides', 'G', 'g', Datetime.now().addHours(-1));
        DigestBatch.sender = new FailingSender();
        runBatch('Daily');
        Digest_Log__c log = [SELECT Status__c, Failure_Reason__c FROM Digest_Log__c];
        System.assertEquals('Failed', log.Status__c);
        System.assert(log.Failure_Reason__c.contains('provider down'));
        System.assertEquals(lastBefore, reload(s.Id).Last_Sent_At__c);
    }

    @IsTest static void cardsAreCappedAtTwentyFive() {
        setup('dana.rivera@example.com');
        dueSub('Monthly', null, true);
        List<Doc_Change__c> many = new List<Doc_Change__c>();
        for (Integer i = 0; i < 30; i++) {
            many.add(change('guides', 'Page ' + (i < 10 ? '0' : '') + i, 'summary ' + i, Datetime.now().addHours(-1)));
        }
        insert many;
        runBatch('Monthly');
        Digest_Log__c log = [SELECT Html_Preview__c, Change_Count__c, Change_Ids__c, Subject__c FROM Digest_Log__c];
        System.assertEquals(30, log.Change_Count__c);
        System.assertEquals('Developer docs updates: 30 changes this month', log.Subject__c);
        System.assertEquals(25, log.Html_Preview__c.countMatches('View page</a>'));
        System.assert(log.Html_Preview__c.contains('and 5 more changes'));
        System.assert(log.Html_Preview__c.contains('view all on the docs site'));
        System.assertEquals(30, ((List<Object>) JSON.deserializeUntyped(log.Change_Ids__c)).size());
    }

    @IsTest static void singleExtraCardUsesSingularMore() {
        setup('dana.rivera@example.com');
        Partner_Subscription__c s = dueSub('Daily', null, true);
        List<Doc_Change__c> many = new List<Doc_Change__c>();
        for (Integer i = 0; i < 26; i++) {
            many.add(change('guides', 'P' + i, 's', Datetime.now().addHours(-1)));
        }
        insert many;
        runBatch('Daily');
        System.assert([SELECT Html_Preview__c FROM Digest_Log__c].Html_Preview__c.contains('and 1 more change &mdash;'));
    }

    @IsTest static void concurrentRunIsAbortedAndStaleRunIsFailed() {
        setup('dana.rivera@example.com');
        dueSub('Daily', null, true);
        insert change('guides', 'G', 'g', Datetime.now().addHours(-1));
        Digest_Run__c active = new Digest_Run__c(Cadence__c = 'Daily', Status__c = 'Running', Started_At__c = Datetime.now().addMinutes(-10));
        insert active;
        runBatch('Daily');
        System.assertEquals(0, [SELECT COUNT() FROM Digest_Log__c]);
        Digest_Run__c aborted = [SELECT Status__c, Failure_Reason__c FROM Digest_Run__c WHERE Id != :active.Id];
        System.assertEquals('Failed', aborted.Status__c);
        System.assertEquals('Concurrent run', aborted.Failure_Reason__c);
        System.assertEquals('Running', [SELECT Status__c FROM Digest_Run__c WHERE Id = :active.Id].Status__c);
    }

    @IsTest static void staleRunningRunIsMarkedFailedAndNewRunProceeds() {
        setup('dana.rivera@example.com');
        dueSub('Daily', null, true);
        insert change('guides', 'G', 'g', Datetime.now().addHours(-1));
        Digest_Run__c stale = new Digest_Run__c(Cadence__c = 'Daily', Status__c = 'Running', Started_At__c = Datetime.now().addHours(-3));
        Digest_Run__c otherCadence = new Digest_Run__c(Cadence__c = 'Weekly', Status__c = 'Running', Started_At__c = Datetime.now().addMinutes(-5));
        insert new List<Digest_Run__c>{ stale, otherCadence };
        runBatch('Daily');
        Digest_Run__c s = [SELECT Status__c, Failure_Reason__c FROM Digest_Run__c WHERE Id = :stale.Id];
        System.assertEquals('Failed', s.Status__c);
        System.assertEquals('Stale', s.Failure_Reason__c);
        System.assertEquals(1, [SELECT COUNT() FROM Digest_Log__c WHERE Status__c = 'Sent']);
    }

    @IsTest static void missingLastSentFallsBackToActivation() {
        setup('dana.rivera@example.com');
        Partner_Subscription__c s = dueSub('Daily', null, true);
        s.Last_Sent_At__c = null;
        s.Activated_At__c = Datetime.now().addDays(-2);
        update s;
        insert new List<Doc_Change__c>{
            change('guides', 'Old', 'o', Datetime.now().addDays(-3)),
            change('guides', 'New', 'n', Datetime.now().addDays(-1)) };
        runBatch('Daily');
        System.assertEquals(1, [SELECT Change_Count__c FROM Digest_Log__c].Change_Count__c);
    }

    @IsTest static void changesAfterWindowEndAreExcluded() {
        setup('dana.rivera@example.com');
        dueSub('Daily', null, true);
        insert change('guides', 'Late', 'l', windowEnd.addMinutes(1));
        runBatch('Daily');
        System.assertEquals(0, [SELECT COUNT() FROM Digest_Log__c]);
    }
}
