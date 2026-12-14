/**
 * Lifecycle rules for Partner_Subscription__c (before insert / before update).
 *  - inserted active, or inactive -> active: Last_Sent_At__c = now (only changes
 *    since activation), Activated_At__c = now, Next_Send_At__c = next slot.
 *  - active -> inactive: Deactivated_At__c = now; preferences are kept.
 *  - cadence change while active: Next_Send_At__c recomputed; Last_Sent_At__c untouched.
 *  - sections change: nothing touched (catch-up on the next digest).
 *  - validation: an active subscription needs Follow_All__c or at least one section,
 *    and a cadence.
 */
public with sharing class PartnerSubscriptionTriggerHandler {

    @TestVisible static Datetime nowOverride;

    static Datetime now() {
        return nowOverride != null ? nowOverride : Datetime.now();
    }

    public static void handle(List<Partner_Subscription__c> records, Map<Id, Partner_Subscription__c> oldMap, Boolean isInsert) {
        Datetime ts = now();
        for (Partner_Subscription__c s : records) {
            Partner_Subscription__c old = isInsert ? null : oldMap.get(s.Id);
            Boolean wasActive = old != null && old.Active__c == true;
            Boolean isActive = s.Active__c == true;

            if (isActive) {
                if (!validate(s)) {
                    continue;
                }
                if (!wasActive) {
                    s.Last_Sent_At__c = ts;
                    s.Activated_At__c = ts;
                    s.Next_Send_At__c = DigestSchedule.nextSlot(s.Cadence__c, ts);
                } else if (s.Cadence__c != old.Cadence__c) {
                    s.Next_Send_At__c = DigestSchedule.nextSlot(s.Cadence__c, ts);
                }
            } else if (wasActive) {
                s.Deactivated_At__c = ts;
            }
        }
    }

    private static Boolean validate(Partner_Subscription__c s) {
        if (String.isBlank(s.Cadence__c)) {
            s.Cadence__c.addError('An active subscription needs a cadence.');
            return false;
        }
        if (s.Follow_All__c != true && String.isBlank(s.Sections__c)) {
            s.Sections__c.addError('An active subscription must follow all sections or select at least one section.');
            return false;
        }
        return true;
    }
}
