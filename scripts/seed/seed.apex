// Fictional seed data for the digest demo. Idempotent: safe to run many times.
// Run: sf apex run --file scripts/seed/seed.apex --target-org devorg
List<Account> accts = [SELECT Id FROM Account WHERE Name = 'Acme Partner Sandbox Co.' LIMIT 1];
Account acct = accts.isEmpty() ? new Account(Name = 'Acme Partner Sandbox Co.') : accts[0];
if (acct.Id == null) { insert acct; }

// email, first, last, cadence, sections, followAll, active
List<List<Object>> people = new List<List<Object>>{
    new List<Object>{ 'dana.rivera@example.com', 'Dana', 'Rivera', 'Daily', 'api-reference', false, true },
    new List<Object>{ 'lee.okafor@example.com', 'Lee', 'Okafor', 'Weekly', null, true, true },
    new List<Object>{ 'sam.patel@example.com', 'Sam', 'Patel', 'Monthly', 'tutorials', false, false }
};

Set<String> emails = new Set<String>();
for (List<Object> p : people) { emails.add((String) p[0]); }
Map<String, Contact> contactByEmail = new Map<String, Contact>();
for (Contact c : [SELECT Id, Email FROM Contact WHERE Email IN :emails]) { contactByEmail.put(c.Email, c); }

for (List<Object> p : people) {
    String email = (String) p[0];
    if (!contactByEmail.containsKey(email)) {
        Contact c = new Contact(AccountId = acct.Id, Email = email, FirstName = (String) p[1], LastName = (String) p[2]);
        insert c;
        contactByEmail.put(email, c);
    }
}

Set<Id> contactIds = new Set<Id>();
for (Contact c : contactByEmail.values()) { contactIds.add(c.Id); }
Set<Id> haveSub = new Set<Id>();
for (Partner_Subscription__c s : [SELECT Contact__c FROM Partner_Subscription__c WHERE Contact__c IN :contactIds]) { haveSub.add(s.Contact__c); }

List<Partner_Subscription__c> toInsert = new List<Partner_Subscription__c>();
for (List<Object> p : people) {
    Contact c = contactByEmail.get((String) p[0]);
    if (haveSub.contains(c.Id)) { continue; }
    toInsert.add(new Partner_Subscription__c(Contact__c = c.Id, Cadence__c = (String) p[3],
        Sections__c = (String) p[4], Follow_All__c = (Boolean) p[5], Active__c = (Boolean) p[6]));
}
insert toInsert;
System.debug('Seed done. New subscriptions: ' + toInsert.size());
