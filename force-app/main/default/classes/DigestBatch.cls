/**
 * Builds one digest per eligible subscription for a cadence and a fixed windowEnd.
 *
 * Window semantics: a change belongs to a digest when
 *   subscription.Last_Sent_At__c < change.Received_At__c <= windowEnd
 * (exclusive start, inclusive end), so back-to-back windows never overlap or leave gaps.
 *
 * Idempotency: key = subscriptionId:windowEnd(ms). Re-running the same windowEnd never
 * creates a second log (unique external id on Digest_Log__c).
 *
 * Retry semantics: on a Failed log (missing email, sender error) Last_Sent_At__c and
 * Next_Send_At__c stay as they are, so the next run of the cadence retries with a wider window.
 */
public with sharing class DigestBatch implements Database.Batchable<SObject>, Database.Stateful {

    public static final Integer MAX_CARDS = 25;
    public static final Integer MAX_IDS_STORED = 1500;
    public static final Integer STALE_HOURS = 2;
    public static final String PREFERENCES_URL = 'https://portal.example.com/preferences';
    public static final String DOCS_SITE_URL = 'https://docs.example.com';

    /** Replaceable in tests; production uses the log-only simulation. */
    @TestVisible static DigestSender sender = new LogOnlyDigestSender();

    public final String cadence;
    public final Datetime windowEnd;

    private Id runId;
    private Boolean aborted = false;
    private Integer eligible = 0;
    private Integer sent = 0;
    private Integer skippedEmpty = 0;
    private Integer failed = 0;
    private Set<Id> changeIdsSeen = new Set<Id>();

    public DigestBatch(String cadence, Datetime windowEnd) {
        this.cadence = cadence;
        this.windowEnd = windowEnd;
    }

    public Database.QueryLocator start(Database.BatchableContext bc) {
        Datetime ts = Datetime.now();
        List<Digest_Run__c> running = [
            SELECT Id, Started_At__c FROM Digest_Run__c
            WHERE Status__c = 'Running' AND Cadence__c = :cadence];
        Boolean concurrent = false;
        List<Digest_Run__c> stale = new List<Digest_Run__c>();
        for (Digest_Run__c r : running) {
            if (r.Started_At__c != null && r.Started_At__c > ts.addHours(-STALE_HOURS)) {
                concurrent = true;
            } else {
                r.Status__c = 'Failed';
                r.Failure_Reason__c = 'Stale';
                r.Finished_At__c = ts;
                stale.add(r);
            }
        }
        if (!stale.isEmpty()) {
            update stale;
        }
        Digest_Run__c run = new Digest_Run__c(
            Cadence__c = cadence, Window_End__c = windowEnd, Started_At__c = ts,
            Status__c = concurrent ? 'Failed' : 'Running',
            Failure_Reason__c = concurrent ? 'Concurrent run' : null,
            Finished_At__c = concurrent ? ts : null);
        insert run;
        runId = run.Id;
        aborted = concurrent;
        if (concurrent) {
            return Database.getQueryLocator([SELECT Id FROM Partner_Subscription__c WHERE Id = null]);
        }
        return Database.getQueryLocator([
            SELECT Id, Cadence__c, Sections__c, Follow_All__c, Last_Sent_At__c, Activated_At__c, CreatedDate,
                   Contact__c, Contact__r.FirstName, Contact__r.Email
            FROM Partner_Subscription__c
            WHERE Active__c = true AND Cadence__c = :cadence
              AND Next_Send_At__c <= :windowEnd AND Contact__c != null
            ORDER BY Id]);
    }

    public void execute(Database.BatchableContext bc, List<Partner_Subscription__c> scope) {
        if (aborted || scope.isEmpty()) {
            return;
        }
        eligible += scope.size();

        Datetime minLast = null;
        Map<Id, Datetime> lastById = new Map<Id, Datetime>();
        Map<String, String> keyBySub = new Map<String, String>();
        for (Partner_Subscription__c s : scope) {
            Datetime last = effectiveLastSent(s);
            lastById.put(s.Id, last);
            keyBySub.put(s.Id, s.Id + ':' + windowEnd.getTime());
            if (minLast == null || last < minLast) {
                minLast = last;
            }
        }

        // One query for the whole scope; matching per subscription is done in memory.
        List<Doc_Change__c> changes = [
            SELECT Id, Section__c, Title__c, Summary__c, Url__c, Change_Type__c, Received_At__c
            FROM Doc_Change__c
            WHERE Received_At__c > :minLast AND Received_At__c <= :windowEnd
            ORDER BY Section__c, Title__c, Id];
        for (Doc_Change__c c : changes) {
            changeIdsSeen.add(c.Id);
        }

        Set<String> existingKeys = new Set<String>();
        for (Digest_Log__c l : [SELECT Idempotency_Key__c FROM Digest_Log__c WHERE Idempotency_Key__c IN :keyBySub.values()]) {
            existingKeys.add(l.Idempotency_Key__c);
        }

        List<Digest_Log__c> logs = new List<Digest_Log__c>();
        List<Partner_Subscription__c> logSubs = new List<Partner_Subscription__c>();
        List<Partner_Subscription__c> emptySubs = new List<Partner_Subscription__c>();

        for (Partner_Subscription__c s : scope) {
            Datetime last = lastById.get(s.Id);
            List<Doc_Change__c> matched = match(s, last, changes);
            if (matched.isEmpty()) {
                skippedEmpty++;
                // Advance the schedule only; Last_Sent_At__c is unchanged.
                emptySubs.add(new Partner_Subscription__c(Id = s.Id,
                    Next_Send_At__c = DigestSchedule.nextSlot(cadence, windowEnd)));
                continue;
            }
            String key = keyBySub.get(s.Id);
            if (existingKeys.contains(key)) {
                continue;
            }
            logs.add(buildLog(s, last, matched, key));
            logSubs.add(s);
        }

        if (!emptySubs.isEmpty()) {
            update emptySubs;
        }
        saveLogs(logs, logSubs);
    }

    public void finish(Database.BatchableContext bc) {
        if (aborted || runId == null) {
            return;
        }
        update new Digest_Run__c(
            Id = runId, Status__c = 'Completed', Finished_At__c = Datetime.now(),
            Eligible_Count__c = eligible, Sent_Count__c = sent,
            Skipped_Empty_Count__c = skippedEmpty, Failed_Count__c = failed,
            Changes_In_Window__c = changeIdsSeen.size());
    }

    // ---- internals -------------------------------------------------------

    private void saveLogs(List<Digest_Log__c> logs, List<Partner_Subscription__c> logSubs) {
        if (logs.isEmpty()) {
            return;
        }
        List<Partner_Subscription__c> toUpdate = new List<Partner_Subscription__c>();
        List<Database.SaveResult> results = Database.insert(logs, false);
        for (Integer i = 0; i < logs.size(); i++) {
            if (!results[i].isSuccess()) {
                // Most likely a duplicate key from a concurrent run: treat as already handled.
                continue;
            }
            if (logs[i].Status__c == 'Sent') {
                sent++;
                toUpdate.add(new Partner_Subscription__c(Id = logSubs[i].Id,
                    Last_Sent_At__c = windowEnd,
                    Next_Send_At__c = DigestSchedule.nextSlot(cadence, windowEnd)));
            } else {
                failed++;
            }
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    private Digest_Log__c buildLog(Partner_Subscription__c s, Datetime last, List<Doc_Change__c> matched, String key) {
        List<Id> ids = new List<Id>();
        for (Doc_Change__c c : matched) {
            ids.add(c.Id);
        }
        if (ids.size() > MAX_IDS_STORED) {
            List<Id> trimmed = new List<Id>();
            for (Integer i = 0; i < MAX_IDS_STORED; i++) {
                trimmed.add(ids[i]);
            }
            ids = trimmed;
        }
        Digest_Log__c log = new Digest_Log__c(
            Run__c = runId, Subscription__c = s.Id, Idempotency_Key__c = key,
            Window_Start__c = last, Window_End__c = windowEnd,
            Change_Count__c = matched.size(), Change_Ids__c = JSON.serialize(ids),
            Recipient_Email__c = s.Contact__r.Email,
            Subject__c = buildSubject(cadence, matched.size()));
        if (String.isBlank(s.Contact__r.Email)) {
            log.Status__c = 'Failed';
            log.Failure_Reason__c = 'Missing contact email';
            return log;
        }
        log.Html_Preview__c = buildHtml(s, last, matched);
        try {
            sender.send(log.Recipient_Email__c, log.Subject__c, log.Html_Preview__c);
            log.Status__c = 'Sent';
        } catch (Exception e) {
            log.Status__c = 'Failed';
            log.Failure_Reason__c = ('Send error: ' + e.getMessage()).left(255);
        }
        return log;
    }

    @TestVisible
    static Datetime effectiveLastSent(Partner_Subscription__c s) {
        if (s.Last_Sent_At__c != null) {
            return s.Last_Sent_At__c;
        }
        return s.Activated_At__c != null ? s.Activated_At__c : s.CreatedDate;
    }

    @TestVisible
    static List<Doc_Change__c> match(Partner_Subscription__c s, Datetime last, List<Doc_Change__c> changes) {
        Set<String> sections = new Set<String>();
        if (String.isNotBlank(s.Sections__c)) {
            sections.addAll(s.Sections__c.split(';'));
        }
        List<Doc_Change__c> out = new List<Doc_Change__c>();
        for (Doc_Change__c c : changes) {
            if (c.Received_At__c > last && (s.Follow_All__c == true || sections.contains(c.Section__c))) {
                out.add(c);
            }
        }
        return out;
    }

    @TestVisible
    static String buildSubject(String cadence, Integer count) {
        String period = cadence == DigestSchedule.DAILY ? 'today'
            : (cadence == DigestSchedule.WEEKLY ? 'this week' : 'this month');
        return 'Developer docs updates: ' + count + (count == 1 ? ' change ' : ' changes ') + period;
    }

    private static String esc(String v) {
        return v == null ? '' : v.escapeHtml4();
    }

    private static String sectionLabel(String section) {
        return section == null ? '' : section.replace('-', ' ').capitalize();
    }

    private static String fmt(Datetime dt) {
        return dt.formatGmt('MMM d, yyyy HH:mm') + ' UTC';
    }

    @TestVisible
    String buildHtml(Partner_Subscription__c s, Datetime last, List<Doc_Change__c> matched) {
        String name = String.isNotBlank(s.Contact__r.FirstName) ? s.Contact__r.FirstName : 'there';
        Integer total = matched.size();
        String followed = s.Follow_All__c == true ? 'all sections' : '';
        if (s.Follow_All__c != true) {
            List<String> labels = new List<String>();
            for (String sec : s.Sections__c.split(';')) {
                labels.add(sectionLabel(sec));
            }
            followed = String.join(labels, ', ');
        }
        String font = 'font-family:Arial,Helvetica,sans-serif;';
        String h = '<div style="' + font + 'max-width:600px;margin:0 auto;padding:16px;color:#222222;">';
        h += '<h2 style="margin:0 0 8px 0;color:#0b3d91;">' + esc(buildSubject(cadence, total)) + '</h2>';
        h += '<p style="margin:0 0 4px 0;">Hi ' + esc(name) + ',</p>';
        h += '<p style="margin:0 0 16px 0;color:#555555;">Here is what changed in the Acme Payments API docs between '
            + esc(fmt(last)) + ' and ' + esc(fmt(windowEnd)) + '.</p>';
        Integer shown = Math.min(total, MAX_CARDS);
        for (Integer i = 0; i < shown; i++) {
            h += card(matched[i]);
        }
        if (total > MAX_CARDS) {
            Integer more = total - MAX_CARDS;
            h += '<p style="margin:0 0 16px 0;">and ' + more + ' more ' + (more == 1 ? 'change' : 'changes')
                + ' &mdash; <a href="' + esc(DOCS_SITE_URL) + '" style="color:#0b5cd5;">view all on the docs site</a></p>';
        }
        h += '<hr style="border:0;border-top:1px solid #dddddd;margin:16px 0;"/>';
        h += '<p style="font-size:12px;color:#777777;margin:0;">You receive this ' + esc(cadence.toLowerCase())
            + ' digest for: ' + esc(followed) + '. <a href="' + esc(PREFERENCES_URL)
            + '" style="color:#777777;">Manage preferences</a></p>';
        h += '</div>';
        return h;
    }

    private static String card(Doc_Change__c c) {
        String type = c.Change_Type__c == null ? '' : c.Change_Type__c;
        String h = '<div style="border:1px solid #dddddd;border-radius:6px;padding:12px;margin:0 0 12px 0;">';
        h += '<div style="font-size:11px;text-transform:uppercase;color:#0b3d91;letter-spacing:0.5px;">'
            + esc(sectionLabel(c.Section__c)) + ' &middot; ' + esc(type) + '</div>';
        h += '<div style="font-size:16px;font-weight:bold;margin:4px 0;">' + esc(c.Title__c) + '</div>';
        h += '<div style="font-size:14px;margin:0 0 8px 0;">' + esc(c.Summary__c) + '</div>';
        if (type == 'removed') {
            h += '<div style="font-size:13px;color:#777777;">This page was removed.</div>';
        } else if (c.Url__c != null && c.Url__c.startsWith('https://')) {
            h += '<a href="' + esc(c.Url__c) + '" style="font-size:14px;color:#0b5cd5;">View page</a>';
        }
        h += '</div>';
        return h;
    }
}
