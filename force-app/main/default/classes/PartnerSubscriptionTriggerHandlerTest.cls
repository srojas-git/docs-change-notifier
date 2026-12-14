@IsTest
private class PartnerSubscriptionTriggerHandlerTest {

    private static Contact makeContact() {
        Account a = new Account(Name = 'Acme Partner Sandbox Co.');
        insert a;
        Contact c = new Contact(AccountId = a.Id, FirstName = 'Dana', LastName = 'Rivera', Email = 'dana.rivera@example.com');
        insert c;
        return c;
    }

    private static Partner_Subscription__c sub(Id contactId, Boolean active, String cadence, String sections, Boolean followAll) {
        return new Partner_Subscription__c(Contact__c = contactId, Active__c = active, Cadence__c = cadence,
            Sections__c = sections, Follow_All__c = followAll);
    }

    private static Partner_Subscription__c reload(Id id) {
        return [SELECT Active__c, Cadence__c, Sections__c, Follow_All__c, Last_Sent_At__c, Next_Send_At__c,
                       Activated_At__c, Deactivated_At__c FROM Partner_Subscription__c WHERE Id = :id];
    }

    @IsTest static void insertActiveSetsDates() {
        Contact c = makeContact();
        Datetime before = Datetime.now().addSeconds(-1); // DB stores whole seconds
        Partner_Subscription__c s = sub(c.Id, true, 'Daily', 'api-reference', false);
        insert s;
        Partner_Subscription__c r = reload(s.Id);
        System.assert(r.Last_Sent_At__c >= before);
        System.assertEquals(r.Last_Sent_At__c, r.Activated_At__c);
        System.assertEquals(DigestSchedule.nextSlot('Daily', r.Activated_At__c), r.Next_Send_At__c);
        System.assertEquals(null, r.Deactivated_At__c);
    }

    @IsTest static void insertInactiveSetsNothing() {
        Contact c = makeContact();
        Partner_Subscription__c s = sub(c.Id, false, 'Monthly', null, false);
        insert s;
        Partner_Subscription__c r = reload(s.Id);
        System.assertEquals(null, r.Last_Sent_At__c);
        System.assertEquals(null, r.Next_Send_At__c);
        System.assertEquals(null, r.Activated_At__c);
    }

    @IsTest static void deactivateKeepsPreferencesAndReactivationResets() {
        Contact c = makeContact();
        Partner_Subscription__c s = sub(c.Id, true, 'Weekly', 'guides;tutorials', false);
        insert s;
        s.Last_Sent_At__c = Datetime.now().addDays(-10);
        update s;

        s.Active__c = false;
        update s;
        Partner_Subscription__c off = reload(s.Id);
        System.assertNotEquals(null, off.Deactivated_At__c);
        System.assertEquals('Weekly', off.Cadence__c);
        System.assert(off.Sections__c.contains('guides') && off.Sections__c.contains('tutorials'));
        System.assertEquals(Datetime.now().addDays(-10).date(), off.Last_Sent_At__c.date());

        Datetime before = Datetime.now().addSeconds(-1); // DB stores whole seconds
        s.Active__c = true;
        update s;
        Partner_Subscription__c reactivated = reload(s.Id);
        System.assert(reactivated.Last_Sent_At__c >= before, 'reactivation resets last sent to now');
        System.assertEquals(DigestSchedule.nextSlot('Weekly', reactivated.Activated_At__c), reactivated.Next_Send_At__c);
    }

    @IsTest static void cadenceChangeRecomputesNextButNotLastSent() {
        Contact c = makeContact();
        Partner_Subscription__c s = sub(c.Id, true, 'Daily', null, true);
        insert s;
        Datetime past = Datetime.now().addDays(-6);
        s.Last_Sent_At__c = past;
        update s;
        s.Cadence__c = 'Weekly';
        update s;
        Partner_Subscription__c r = reload(s.Id);
        System.assertEquals(past, r.Last_Sent_At__c);
        System.assertEquals(DigestSchedule.nextSlot('Weekly', Datetime.now()), r.Next_Send_At__c);
    }

    @IsTest static void sectionsChangeDoesNotTouchLastSent() {
        Contact c = makeContact();
        Partner_Subscription__c s = sub(c.Id, true, 'Daily', 'guides', false);
        insert s;
        Datetime past = Datetime.now().addDays(-3);
        s.Last_Sent_At__c = past;
        update s;
        Datetime nextBefore = reload(s.Id).Next_Send_At__c;
        s.Sections__c = 'guides;api-reference';
        update s;
        Partner_Subscription__c r = reload(s.Id);
        System.assertEquals(past, r.Last_Sent_At__c);
        System.assertEquals(nextBefore, r.Next_Send_At__c);
    }

    @IsTest static void activeWithoutSectionsOrFollowAllIsRejected() {
        Contact c = makeContact();
        Database.SaveResult r = Database.insert(sub(c.Id, true, 'Daily', null, false), false);
        System.assert(!r.isSuccess());
        System.assert(r.getErrors()[0].getMessage().contains('at least one section'));
        // inactive without sections is fine, activating it is not
        Partner_Subscription__c s = sub(c.Id, false, 'Daily', null, false);
        insert s;
        s.Active__c = true;
        Database.SaveResult u = Database.update(s, false);
        System.assert(!u.isSuccess());
        // follow all is enough
        s.Follow_All__c = true;
        System.assert(Database.update(s, false).isSuccess());
    }

    @IsTest static void activeWithoutCadenceIsRejected() {
        Contact c = makeContact();
        Database.SaveResult r = Database.insert(sub(c.Id, true, null, null, true), false);
        System.assert(!r.isSuccess());
        System.assert(r.getErrors()[0].getMessage().contains('cadence'));
    }

    @IsTest static void nowOverrideIsUsed() {
        Contact c = makeContact();
        Datetime fixed = Datetime.newInstanceGmt(2026, 12, 16, 10, 0, 0);
        PartnerSubscriptionTriggerHandler.nowOverride = fixed;
        Partner_Subscription__c s = sub(c.Id, true, 'Daily', null, true);
        insert s;
        Partner_Subscription__c r = reload(s.Id);
        System.assertEquals(fixed, r.Activated_At__c);
        System.assertEquals(Datetime.newInstanceGmt(2026, 12, 17, 13, 0, 0), r.Next_Send_At__c);
    }

    @IsTest static void bulkInsert() {
        Contact c = makeContact();
        List<Partner_Subscription__c> subs = new List<Partner_Subscription__c>();
        for (Integer i = 0; i < 200; i++) {
            subs.add(sub(c.Id, true, 'Daily', null, true));
        }
        insert subs;
        System.assertEquals(200, [SELECT COUNT() FROM Partner_Subscription__c WHERE Next_Send_At__c != null]);
    }
}
