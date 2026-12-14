trigger PartnerSubscriptionTrigger on Partner_Subscription__c (before insert, before update) {
    PartnerSubscriptionTriggerHandler.handle(Trigger.new, Trigger.oldMap, Trigger.isInsert);
}
