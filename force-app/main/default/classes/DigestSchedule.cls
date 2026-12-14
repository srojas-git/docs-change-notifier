/**
 * Next-send-slot calculator for digest cadences. All slots are in UTC.
 *
 * Slot rules (constants below):
 *   Daily   = the next calendar day at 13:00 UTC
 *   Weekly  = the next Monday (strictly after today) at 13:00 UTC
 *   Monthly = the 1st of the next month at 13:00 UTC
 * "Next" is always calendar based, never "now + 24h", so activation time of day
 * does not drift the send time.
 */
public with sharing class DigestSchedule {
    public static final Integer SLOT_HOUR_UTC = 13;
    public static final String DAILY = 'Daily';
    public static final String WEEKLY = 'Weekly';
    public static final String MONTHLY = 'Monthly';

    // 1970-01-05 was a Monday; used to get a locale independent weekday.
    private static final Date KNOWN_MONDAY = Date.newInstance(1970, 1, 5);

    public class ScheduleException extends Exception {}

    /** 0 = Monday ... 6 = Sunday, independent of the user locale. */
    public static Integer mondayBasedDayOfWeek(Date d) {
        Integer m = Math.mod(KNOWN_MONDAY.daysBetween(d), 7);
        return m < 0 ? m + 7 : m;
    }

    public static Datetime nextSlot(String cadence, Datetime fromTime) {
        Date d = fromTime.dateGmt();
        Date target;
        if (cadence == DAILY) {
            target = d.addDays(1);
        } else if (cadence == WEEKLY) {
            target = d.addDays(7 - mondayBasedDayOfWeek(d));
        } else if (cadence == MONTHLY) {
            target = Date.newInstance(d.year(), d.month(), 1).addMonths(1);
        } else {
            throw new ScheduleException('Unknown cadence: ' + cadence);
        }
        return Datetime.newInstanceGmt(target, Time.newInstance(SLOT_HOUR_UTC, 0, 0, 0));
    }
}
