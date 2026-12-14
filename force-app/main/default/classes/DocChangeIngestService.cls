/**
 * Validates and stores one batch of documentation changes (one merge to main).
 * Independent of RestContext so it can be unit tested directly.
 * Validation order: 400 (envelope) -> 413 (size) -> 400 (per change) -> 422 (section / URL)
 * -> idempotency (200 duplicate) -> insert (201). Never logs or echoes the payload.
 */
public with sharing class DocChangeIngestService {

    public static final Integer MAX_CHANGES = 200;
    public static final Integer MAX_SUMMARY = 2000;
    public static final Integer MAX_ERRORS = 20;
    public static final String ALLOWED_HOST = 'docs.example.com';
    public static final Set<String> CHANGE_TYPES = new Set<String>{ 'added', 'updated', 'removed' };

    public class Result {
        public Integer statusCode;
        public String key;
        public Map<String, Object> body;
    }

    /** Test seam: simulate a concurrent insert of the same key, or a DML failure. */
    @TestVisible private static Boolean simulateRace = false;
    @TestVisible private static Boolean simulateDmlFailure = false;

    public static Result error(Integer code, String message) {
        return error(code, new List<String>{ message }, null);
    }

    public static Result error(Integer code, List<String> messages, Map<String, Object> extra) {
        Result r = new Result();
        r.statusCode = code;
        r.body = new Map<String, Object>{ 'status' => 'error', 'code' => code, 'errors' => messages };
        if (extra != null) {
            r.body.putAll(extra);
        }
        return r;
    }

    public Result ingest(String rawBody) {
        if (String.isBlank(rawBody)) {
            return error(400, 'Request body is empty.');
        }
        Object parsed;
        try {
            parsed = JSON.deserializeUntyped(rawBody);
        } catch (Exception e) {
            return error(400, 'Malformed JSON.');
        }
        if (!(parsed instanceof Map<String, Object>)) {
            return error(400, 'Body must be a JSON object.');
        }
        Map<String, Object> root = (Map<String, Object>) parsed;

        // Phase 1: envelope (400)
        List<String> errs = new List<String>();
        String repo = text(root, 'repo', 'repo', errs);
        String branch = text(root, 'branch', 'branch', errs);
        String sha = text(root, 'commitSha', 'commitSha', errs);
        String committedAtRaw = text(root, 'committedAt', 'committedAt', errs);
        String summary = text(root, 'summary', 'summary', errs);
        if (repo != null && repo.length() > 200) {
            errs.add('repo is too long (max 200).');
        }
        if (branch != null && branch.length() > 100) {
            errs.add('branch is too long (max 100).');
        }
        if (sha != null && !Pattern.matches('[0-9a-fA-F]{40}', sha)) {
            errs.add('commitSha must be 40 hexadecimal characters.');
        }
        Datetime committedAt = null;
        if (committedAtRaw != null) {
            try {
                committedAt = (Datetime) JSON.deserialize(JSON.serialize(committedAtRaw), Datetime.class);
            } catch (Exception e) {
                errs.add('committedAt is not a valid ISO-8601 date-time.');
            }
        }
        if (summary != null && summary.length() > MAX_SUMMARY) {
            errs.add('summary exceeds ' + MAX_SUMMARY + ' characters.');
        }
        Object changesRaw = root.get('changes');
        List<Object> changes = null;
        if (changesRaw == null) {
            errs.add('changes is required.');
        } else if (!(changesRaw instanceof List<Object>)) {
            errs.add('changes must be an array.');
        } else {
            changes = (List<Object>) changesRaw;
            if (changes.isEmpty()) {
                errs.add('changes must not be empty.');
            }
        }
        if (!errs.isEmpty()) {
            return error(400, cap(errs), null);
        }

        // Phase 2: size (413)
        if (changes.size() > MAX_CHANGES) {
            return error(413, 'Too many changes (max ' + MAX_CHANGES + ').');
        }

        // Phase 3: per-change shape (400)
        Set<String> seenPaths = new Set<String>();
        List<Map<String, Object>> items = new List<Map<String, Object>>();
        for (Integer i = 0; i < changes.size(); i++) {
            String p = 'changes[' + i + ']';
            if (!(changes[i] instanceof Map<String, Object>)) {
                errs.add(p + ' must be an object.');
                continue;
            }
            Map<String, Object> c = (Map<String, Object>) changes[i];
            String path = text(c, 'path', p + '.path', errs);
            String section = text(c, 'section', p + '.section', errs);
            String title = text(c, 'title', p + '.title', errs);
            String url = text(c, 'url', p + '.url', errs);
            String type = text(c, 'changeType', p + '.changeType', errs);
            if (path != null && path.length() > 255) {
                errs.add(p + '.path is too long (max 255).');
            } else if (path != null && !seenPaths.add(path)) {
                errs.add(p + '.path appears more than once in this payload.');
            }
            if (title != null && title.length() > 255) {
                errs.add(p + '.title is too long (max 255).');
            }
            if (type != null && !CHANGE_TYPES.contains(type)) {
                errs.add(p + '.changeType must be added, updated or removed.');
            }
            items.add(new Map<String, Object>{
                'path' => path, 'section' => section, 'title' => title, 'url' => url, 'type' => type
            });
        }
        if (!errs.isEmpty()) {
            return error(400, cap(errs), null);
        }

        // Phase 4: semantic (422), whole batch rejected
        List<String> validSections = validSections();
        Set<String> sectionSet = new Set<String>(validSections);
        for (Integer i = 0; i < items.size(); i++) {
            String p = 'changes[' + i + ']';
            if (!sectionSet.contains((String) items[i].get('section'))) {
                errs.add(p + '.section is not a known section.');
            }
            if (!isAllowedUrl((String) items[i].get('url'))) {
                errs.add(p + '.url must be https on ' + ALLOWED_HOST + ' without credentials.');
            }
        }
        if (!errs.isEmpty()) {
            return error(422, cap(errs), new Map<String, Object>{ 'validSections' => validSections });
        }

        // Phase 5: idempotency and insert
        String key = repo + ':' + sha.toLowerCase();
        Result r = new Result();
        r.key = key;
        if (exists(key)) {
            return duplicate(key);
        }
        Savepoint sp = Database.setSavepoint();
        try {
            Datetime now = Datetime.now();
            if (simulateRace) {
                insert new Doc_Change_Batch__c(Unique_Key__c = key, Repo__c = repo,
                    Commit_Sha__c = sha.toLowerCase(), Received_At__c = now);
            }
            Doc_Change_Batch__c batch = new Doc_Change_Batch__c(
                Unique_Key__c = key, Repo__c = repo, Branch__c = branch,
                Commit_Sha__c = sha.toLowerCase(), Committed_At__c = committedAt,
                Summary__c = summary, Received_At__c = now);
            insert batch;
            List<Doc_Change__c> rows = new List<Doc_Change__c>();
            for (Map<String, Object> it : items) {
                rows.add(new Doc_Change__c(
                    Batch__c = batch.Id, Path__c = (String) it.get('path'),
                    Section__c = (String) it.get('section'), Title__c = (String) it.get('title'),
                    Url__c = (String) it.get('url'), Change_Type__c = (String) it.get('type'),
                    Summary__c = summary, Received_At__c = now));
            }
            if (simulateDmlFailure) {
                rows.add(new Doc_Change__c());
            }
            insert rows;
        } catch (DmlException e) {
            Database.rollback(sp);
            if (e.getDmlType(0) == StatusCode.DUPLICATE_VALUE) {
                return duplicate(key);
            }
            Result f = error(500, 'Could not store the batch. Nothing was saved.');
            f.key = key;
            return f;
        }
        r.statusCode = 201;
        r.body = new Map<String, Object>{
            'status' => 'created', 'batchKey' => key, 'changeCount' => items.size() };
        return r;
    }

    private static Result duplicate(String key) {
        Result r = new Result();
        r.key = key;
        r.statusCode = 200;
        r.body = new Map<String, Object>{ 'status' => 'duplicate' };
        return r;
    }

    private static Boolean exists(String key) {
        return ![SELECT Id FROM Doc_Change_Batch__c WHERE Unique_Key__c = :key LIMIT 1].isEmpty();
    }

    public static List<String> validSections() {
        List<String> out = new List<String>();
        for (Schema.PicklistEntry pe : Doc_Change__c.Section__c.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                out.add(pe.getValue());
            }
        }
        return out;
    }

    /** https only, host exactly docs.example.com, no userinfo, no whitespace. */
    public static Boolean isAllowedUrl(String url) {
        if (String.isBlank(url) || url.length() > 255 || url != url.trim()) {
            return false;
        }
        if (!url.toLowerCase().startsWith('https://')) {
            return false;
        }
        String rest = url.substring(8);
        Integer stop = rest.length();
        for (String d : new List<String>{ '/', '?', '#' }) {
            Integer idx = rest.indexOf(d);
            if (idx >= 0 && idx < stop) {
                stop = idx;
            }
        }
        String authority = rest.substring(0, stop);
        if (authority.contains('@') || authority.contains('\\')) {
            return false;
        }
        if (Pattern.compile('\\s').matcher(url).find()) {
            return false;
        }
        return authority.toLowerCase() == ALLOWED_HOST;
    }

    private static String text(Map<String, Object> src, String field, String label, List<String> errs) {
        Object v = src.get(field);
        if (v == null) {
            errs.add(label + ' is required.');
            return null;
        }
        if (!(v instanceof String)) {
            errs.add(label + ' must be a string.');
            return null;
        }
        String s = ((String) v).trim();
        if (s.length() == 0) {
            errs.add(label + ' must not be blank.');
            return null;
        }
        return s;
    }

    private static List<String> cap(List<String> errs) {
        if (errs.size() <= MAX_ERRORS) {
            return errs;
        }
        List<String> out = new List<String>();
        for (Integer i = 0; i < MAX_ERRORS; i++) {
            out.add(errs[i]);
        }
        out.add('... and ' + (errs.size() - MAX_ERRORS) + ' more.');
        return out;
    }
}
