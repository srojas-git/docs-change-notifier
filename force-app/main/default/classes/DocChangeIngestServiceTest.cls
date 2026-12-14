@IsTest
private class DocChangeIngestServiceTest {

    private static final String SHA = 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678';

    private static Map<String, Object> payload() {
        return new Map<String, Object>{
            'repo' => 'acme/payments-docs',
            'branch' => 'main',
            'commitSha' => SHA,
            'committedAt' => '2026-12-01T10:15:30Z',
            'summary' => 'Clarified the getting started steps.',
            'changes' => new List<Object>{ change('content/guides/getting-started.md', 'guides',
                'https://docs.example.com/guides/getting-started') }
        };
    }

    private static Map<String, Object> change(String path, String section, String url) {
        return new Map<String, Object>{
            'path' => path, 'section' => section, 'title' => 'Getting started',
            'url' => url, 'changeType' => 'updated' };
    }

    private static DocChangeIngestService.Result run(Map<String, Object> p) {
        return new DocChangeIngestService().ingest(JSON.serialize(p));
    }

    private static DocChangeIngestService.Result withUrl(String url) {
        Map<String, Object> p = payload();
        p.put('changes', new List<Object>{ change('content/guides/a.md', 'guides', url) });
        return run(p);
    }

    @IsTest static void validPayloadCreates() {
        DocChangeIngestService.Result r = run(payload());
        System.assertEquals(201, r.statusCode);
        System.assertEquals('created', r.body.get('status'));
        System.assertEquals(1, r.body.get('changeCount'));
        Doc_Change_Batch__c b = [SELECT Unique_Key__c, Summary__c, Received_At__c, Change_Count__c FROM Doc_Change_Batch__c];
        System.assertEquals('acme/payments-docs:' + SHA, b.Unique_Key__c);
        System.assertNotEquals(null, b.Received_At__c);
        System.assertEquals(1, b.Change_Count__c);
        Doc_Change__c c = [SELECT Summary__c, Section__c, Change_Type__c FROM Doc_Change__c];
        System.assertEquals(b.Summary__c, c.Summary__c);
        System.assertEquals('guides', c.Section__c);
    }

    @IsTest static void repeatedShaIsDuplicate() {
        run(payload());
        Map<String, Object> p = payload();
        p.put('summary', 'A different summary on a re-run.');
        DocChangeIngestService.Result r = run(p);
        System.assertEquals(200, r.statusCode);
        System.assertEquals('duplicate', r.body.get('status'));
        System.assertEquals(1, [SELECT COUNT() FROM Doc_Change_Batch__c]);
        System.assertEquals(1, [SELECT COUNT() FROM Doc_Change__c]);
        System.assertEquals('Clarified the getting started steps.', [SELECT Summary__c FROM Doc_Change__c].Summary__c);
    }

    @IsTest static void uppercaseShaIsSameKey() {
        run(payload());
        Map<String, Object> p = payload();
        p.put('commitSha', SHA.toUpperCase());
        System.assertEquals(200, run(p).statusCode);
    }

    @IsTest static void raceOnInsertIsDuplicate() {
        DocChangeIngestService.simulateRace = true;
        DocChangeIngestService.Result r = run(payload());
        System.assertEquals(200, r.statusCode);
        System.assertEquals(0, [SELECT COUNT() FROM Doc_Change__c]);
    }

    @IsTest static void dmlFailureRollsBack() {
        DocChangeIngestService.simulateDmlFailure = true;
        DocChangeIngestService.Result r = run(payload());
        System.assertEquals(500, r.statusCode);
        System.assertEquals(0, [SELECT COUNT() FROM Doc_Change_Batch__c]);
    }

    @IsTest static void emptyChanges400() {
        Map<String, Object> p = payload();
        p.put('changes', new List<Object>());
        System.assertEquals(400, run(p).statusCode);
    }

    @IsTest static void missingSummary400() {
        Map<String, Object> p = payload();
        p.remove('summary');
        DocChangeIngestService.Result r = run(p);
        System.assertEquals(400, r.statusCode);
        System.assertEquals('error', r.body.get('status'));
        p.put('summary', '   ');
        System.assertEquals(400, run(p).statusCode);
    }

    @IsTest static void summaryTooLong400() {
        Map<String, Object> p = payload();
        p.put('summary', 'x'.repeat(2001));
        System.assertEquals(400, run(p).statusCode);
        p.put('summary', 'x'.repeat(2000));
        System.assertEquals(201, run(p).statusCode);
    }

    @IsTest static void badSha400() {
        Map<String, Object> p = payload();
        p.put('commitSha', 'abc123');
        System.assertEquals(400, run(p).statusCode);
        p.put('commitSha', 'z'.repeat(40));
        System.assertEquals(400, run(p).statusCode);
    }

    @IsTest static void badDate400() {
        Map<String, Object> p = payload();
        p.put('committedAt', 'yesterday');
        System.assertEquals(400, run(p).statusCode);
    }

    @IsTest static void missingAndWrongTypeFields400() {
        Map<String, Object> p = payload();
        p.remove('repo');
        p.put('branch', 42);
        p.remove('changes');
        System.assertEquals(400, run(p).statusCode);
        p = payload();
        p.put('changes', 'nope');
        System.assertEquals(400, run(p).statusCode);
        p.put('repo', 'r'.repeat(201));
        p.put('branch', 'b'.repeat(101));
        System.assertEquals(400, run(p).statusCode);
    }

    @IsTest static void malformedJson400() {
        DocChangeIngestService svc = new DocChangeIngestService();
        System.assertEquals(400, svc.ingest('{not json').statusCode);
        System.assertEquals(400, svc.ingest('').statusCode);
        System.assertEquals(400, svc.ingest(null).statusCode);
        System.assertEquals(400, svc.ingest('[1,2]').statusCode);
    }

    @IsTest static void changeShapeErrors400() {
        Map<String, Object> p = payload();
        Map<String, Object> bad = change('content/guides/a.md', 'guides', 'https://docs.example.com/guides/a');
        bad.put('title', ' ');
        bad.put('changeType', 'renamed');
        bad.put('path', 'p'.repeat(256));
        p.put('changes', new List<Object>{ bad, 'text' });
        DocChangeIngestService.Result r = run(p);
        System.assertEquals(400, r.statusCode);
        Map<String, Object> bad2 = change('content/guides/a.md', 'guides', 'https://docs.example.com/guides/a');
        bad2.put('title', 't'.repeat(256));
        p.put('changes', new List<Object>{ bad2 });
        System.assertEquals(400, run(p).statusCode);
    }

    @IsTest static void duplicatePathInPayload400() {
        Map<String, Object> p = payload();
        Map<String, Object> c = change('content/guides/a.md', 'guides', 'https://docs.example.com/guides/a');
        p.put('changes', new List<Object>{ c, c });
        System.assertEquals(400, run(p).statusCode);
        System.assertEquals(0, [SELECT COUNT() FROM Doc_Change_Batch__c]);
    }

    @IsTest static void manyErrorsAreCapped() {
        Map<String, Object> p = payload();
        List<Object> list1 = new List<Object>();
        for (Integer i = 0; i < 15; i++) {
            list1.add(change('content/guides/' + i + '.md', 'nope', 'http://evil.example'));
        }
        p.put('changes', list1);
        DocChangeIngestService.Result r = run(p);
        System.assertEquals(422, r.statusCode);
        System.assertEquals(DocChangeIngestService.MAX_ERRORS + 1, ((List<String>) r.body.get('errors')).size());
    }

    @IsTest static void tooManyChanges413() {
        Map<String, Object> p = payload();
        List<Object> list1 = new List<Object>();
        for (Integer i = 0; i < 201; i++) {
            list1.add(change('content/guides/' + i + '.md', 'guides', 'https://docs.example.com/guides/' + i));
        }
        p.put('changes', list1);
        System.assertEquals(413, run(p).statusCode);
        list1.remove(200);
        p.put('changes', list1);
        System.assertEquals(201, run(p).statusCode);
        System.assertEquals(200, [SELECT COUNT() FROM Doc_Change__c]);
    }

    @IsTest static void unknownSection422() {
        Map<String, Object> p = payload();
        p.put('changes', new List<Object>{ change('content/blog/a.md', 'blog', 'https://docs.example.com/blog/a') });
        DocChangeIngestService.Result r = run(p);
        System.assertEquals(422, r.statusCode);
        List<String> valid = (List<String>) r.body.get('validSections');
        System.assert(valid.contains('guides'));
        System.assertEquals(0, [SELECT COUNT() FROM Doc_Change_Batch__c]);
    }

    @IsTest static void invalidUrls422() {
        for (String u : new List<String>{
            'http://docs.example.com/a', 'https://evil.example.com/a', 'https://docs.example.com.evil.io/a',
            'javascript:alert(1)', 'data:text/html,hi', 'https://user:pw@docs.example.com/a',
            'https://docs.example.com@evil.io/a', 'https://docs.example.com:8443/a',
            'https://docs.example.com/a b', 'ftp://docs.example.com/a',
            'https://docs.example.com\\@evil.io', 'https://docs.example.com/' + 'a'.repeat(250) }) {
            System.assertEquals(422, withUrl(u).statusCode, u);
        }
        System.assertEquals(0, [SELECT COUNT() FROM Doc_Change_Batch__c]);
    }

    @IsTest static void validUrlsAccepted() {
        System.assertEquals(201, withUrl('https://docs.example.com').statusCode);
        System.assert(DocChangeIngestService.isAllowedUrl('HTTPS://DOCS.EXAMPLE.COM/x?y=1#z'));
        System.assert(!DocChangeIngestService.isAllowedUrl(null));
        System.assert(!DocChangeIngestService.isAllowedUrl(' https://docs.example.com/a'));
        System.assert(DocChangeIngestService.isAllowedUrl('https://docs.example.com?x=1'));
    }
}
