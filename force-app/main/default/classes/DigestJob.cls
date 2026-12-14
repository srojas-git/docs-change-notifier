/**
 * Schedulable entry point for one cadence. execute() freezes windowEnd at the current
 * time truncated to the minute (UTC) and starts DigestBatch with scope size 50.
 *
 * Time zone: Apex CRON expressions run in the time zone of the user who schedules the job.
 * scheduleAll() converts the 13:00 UTC slot (DigestSchedule) into that user's local time, so
 * the jobs fire at 13:00 UTC at the time of scheduling. Because the CRON is fixed local time,
 * a daylight saving change shifts the UTC fire time by an hour; re-run scheduleAll() after a
 * DST change. A job firing a few minutes late is fine: Next_Send_At__c <= windowEnd still holds.
 */
public with sharing class DigestJob implements Schedulable {

    public static final Integer BATCH_SIZE = 50;
    public static final String NAME_PREFIX = 'Docs Digest - ';

    private final String cadence;

    public DigestJob(String cadence) {
        this.cadence = cadence;
    }

    public void execute(SchedulableContext sc) {
        Datetime n = Datetime.now();
        Datetime windowEnd = Datetime.newInstanceGmt(n.yearGmt(), n.monthGmt(), n.dayGmt(), n.hourGmt(), n.minuteGmt(), 0);
        Database.executeBatch(new DigestBatch(cadence, windowEnd), BATCH_SIZE);
    }

    /** Abort existing "Docs Digest - *" jobs and schedule Daily, Weekly and Monthly. */
    public static List<Id> scheduleAll() {
        List<String> cadences = new List<String>{ DigestSchedule.DAILY, DigestSchedule.WEEKLY, DigestSchedule.MONTHLY };
        Set<String> names = new Set<String>();
        for (String c : cadences) {
            names.add(NAME_PREFIX + c);
        }
        for (CronTrigger ct : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name IN :names]) {
            System.abortJob(ct.Id);
        }
        List<Id> ids = new List<Id>();
        for (String c : cadences) {
            ids.add(System.schedule(NAME_PREFIX + c, cronExpression(c), new DigestJob(c)));
        }
        return ids;
    }

    /** Cron expression (seconds minutes hours day month weekday) in the running user's time zone. */
    @TestVisible
    static String cronExpression(String cadence) {
        Datetime slot = DigestSchedule.nextSlot(cadence, Datetime.now());
        Integer offsetSeconds = UserInfo.getTimeZone().getOffset(slot) / 1000;
        Datetime local = slot.addSeconds(offsetSeconds); // read with the *Gmt getters = user-local wall clock
        String hm = '0 ' + local.minuteGmt() + ' ' + local.hourGmt();
        if (cadence == DigestSchedule.DAILY) {
            return hm + ' * * ?';
        }
        if (cadence == DigestSchedule.WEEKLY) {
            Integer m = DigestSchedule.mondayBasedDayOfWeek(local.dateGmt()); // 0 = Monday
            Integer quartz = m == 6 ? 1 : m + 2; // Quartz: 1 = Sunday ... 7 = Saturday
            return hm + ' ? * ' + quartz;
        }
        return hm + ' ' + local.dayGmt() + ' * ?';
    }
}
