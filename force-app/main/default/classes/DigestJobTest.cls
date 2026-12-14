@IsTest
private class DigestJobTest {

    private static final Set<String> NAMES = new Set<String>{
        'Docs Digest - Daily', 'Docs Digest - Weekly', 'Docs Digest - Monthly' };

    private static Integer jobCount() {
        return [SELECT COUNT() FROM CronTrigger WHERE CronJobDetail.Name IN :NAMES];
    }

    @IsTest static void scheduleAllSchedulesThreeJobsAndReplacesExisting() {
        Test.startTest();
        List<Id> first = DigestJob.scheduleAll();
        System.assertEquals(3, first.size());
        System.assertEquals(3, jobCount());
        DigestJob.scheduleAll(); // aborts then recreates, never duplicates
        System.assertEquals(3, jobCount());
        Test.stopTest();
    }

    @IsTest static void cronShapes() {
        System.assert(Pattern.matches('0 0 \\d+ \\* \\* \\?', DigestJob.cronExpression('Daily')), DigestJob.cronExpression('Daily'));
        System.assert(Pattern.matches('0 0 \\d+ \\? \\* [1-7]', DigestJob.cronExpression('Weekly')), DigestJob.cronExpression('Weekly'));
        System.assert(Pattern.matches('0 0 \\d+ \\d+ \\* \\?', DigestJob.cronExpression('Monthly')), DigestJob.cronExpression('Monthly'));
    }

    @IsTest static void cronUsesRunningUsersTimeZone() {
        Profile p = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce' LIMIT 1];
        User u = new User(Alias = 'digtz', Email = 'digtz@example.com', EmailEncodingKey = 'UTF-8', LastName = 'Tz',
            LanguageLocaleKey = 'en_US', LocaleSidKey = 'en_US', ProfileId = p.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'digtz' + System.currentTimeMillis() + '@example.com.digtest');
        insert u;
        System.runAs(u) {
            Datetime slot = DigestSchedule.nextSlot('Weekly', Datetime.now());
            Integer hour = 13 + UserInfo.getTimeZone().getOffset(slot) / 3600000;
            System.assertEquals('0 0 ' + hour + ' ? * 2', DigestJob.cronExpression('Weekly')); // Monday
            System.assertEquals('0 0 ' + hour + ' * * ?', DigestJob.cronExpression('Daily'));
        }
    }

    @IsTest static void executeStartsBatchWithMinuteTruncatedWindow() {
        Test.startTest();
        new DigestJob('Daily').execute(null);
        Test.stopTest();
        Digest_Run__c run = [SELECT Cadence__c, Window_End__c, Status__c FROM Digest_Run__c];
        System.assertEquals('Daily', run.Cadence__c);
        System.assertEquals(0, run.Window_End__c.secondGmt());
        System.assertEquals('Completed', run.Status__c);
    }
}
