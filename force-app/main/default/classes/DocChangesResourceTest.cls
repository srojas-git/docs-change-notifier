@IsTest
private class DocChangesResourceTest {

    private static final String SHA = 'ffeeddccbbaa00998877665544332211aabbccdd';

    private static User makeUser(Boolean withPermSet) {
        Profile p = [SELECT Id FROM Profile WHERE Name LIKE 'Minimum Access%' LIMIT 1];
        String uniq = String.valueOf(Crypto.getRandomInteger()).replace('-', 'x');
        User u = new User(Alias = 'dcn' + uniq.left(4), Email = 'dcn' + uniq + '@example.com',
            EmailEncodingKey = 'UTF-8', LastName = 'Tester', LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US', ProfileId = p.Id, TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'dcn' + uniq + '@example.com.test');
        insert u;
        if (withPermSet) {
            PermissionSet ps = [SELECT Id FROM PermissionSet WHERE Name = 'Docs_Ingest_Integration'];
            insert new PermissionSetAssignment(AssigneeId = u.Id, PermissionSetId = ps.Id);
        }
        return u;
    }

    private static String body(String summary) {
        return JSON.serialize(new Map<String, Object>{
            'repo' => 'acme/payments-docs', 'branch' => 'main', 'commitSha' => SHA,
            'committedAt' => '2026-12-01T10:15:30Z', 'summary' => summary,
            'changes' => new List<Object>{ new Map<String, Object>{
                'path' => 'content/guides/getting-started.md', 'section' => 'guides',
                'title' => 'Getting started', 'url' => 'https://docs.example.com/guides/getting-started',
                'changeType' => 'updated' } } });
    }

    private static RestResponse post(String payload) {
        RestRequest req = new RestRequest();
        req.requestURI = '/services/apexrest/docchanges/';
        req.httpMethod = 'POST';
        req.requestBody = payload == null ? null : Blob.valueOf(payload);
        RestContext.request = req;
        RestContext.response = new RestResponse();
        DocChangesResource.doPost();
        return RestContext.response;
    }

    @IsTest static void permittedUserCreatesThenDuplicate() {
        User u = makeUser(true);
        System.runAs(u) {
            RestResponse r = post(body('Updated the getting started guide.'));
            System.assertEquals(201, r.statusCode);
            Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(r.responseBody.toString());
            System.assertEquals('created', m.get('status'));
            System.assertEquals('acme/payments-docs:' + SHA, m.get('batchKey'));
            System.assertEquals('application/json', r.headers.get('Content-Type'));

            RestResponse r2 = post(body('Updated the getting started guide.'));
            System.assertEquals(200, r2.statusCode);
            System.assert(r2.responseBody.toString().contains('duplicate'));
        }
        System.assertEquals(1, [SELECT COUNT() FROM Doc_Change_Batch__c]);
    }

    @IsTest static void invalidPayloadsReturnErrors() {
        User u = makeUser(true);
        System.runAs(u) {
            System.assertEquals(400, post('{bad').statusCode);
            System.assertEquals(400, post(null).statusCode);
            System.assertEquals(400, post(body('')).statusCode);
            RestResponse r = post(body('ok').replace('guides', 'blog'));
            System.assertEquals(422, r.statusCode);
            System.assert(r.responseBody.toString().contains('validSections'));
            System.assert(!r.responseBody.toString().contains('Getting started'));
        }
    }

    @IsTest static void invalidUtf8Body400() {
        User u = makeUser(true);
        System.runAs(u) {
            RestRequest req = new RestRequest();
            req.requestBody = EncodingUtil.base64Decode('//79');
            RestContext.request = req;
            RestContext.response = new RestResponse();
            DocChangesResource.doPost();
            System.assertEquals(400, RestContext.response.statusCode);
        }
    }

    @IsTest static void userWithoutPermissionGets403() {
        User u = makeUser(false);
        System.runAs(u) {
            RestResponse r = post(body('Should not be stored.'));
            System.assertEquals(403, r.statusCode);
            Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(r.responseBody.toString());
            System.assertEquals('error', m.get('status'));
        }
        System.assertEquals(0, [SELECT COUNT() FROM Doc_Change_Batch__c]);
    }
}
