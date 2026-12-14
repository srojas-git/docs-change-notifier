@IsTest
private class DigestScheduleTest {

    private static Datetime utc(Integer y, Integer m, Integer d, Integer h, Integer min) {
        return Datetime.newInstanceGmt(y, m, d, h, min, 0);
    }

    @IsTest static void dailyIsNextDayAtSlot() {
        System.assertEquals(utc(2026, 12, 17, 13, 0), DigestSchedule.nextSlot('Daily', utc(2026, 12, 16, 10, 0)));
        System.assertEquals(utc(2026, 12, 17, 13, 0), DigestSchedule.nextSlot('Daily', utc(2026, 12, 16, 14, 30)));
        System.assertEquals(utc(2027, 1, 1, 13, 0), DigestSchedule.nextSlot('Daily', utc(2026, 12, 31, 23, 59)));
    }

    @IsTest static void weeklyIsNextMonday() {
        // 2026-12-14 is a Monday
        System.assertEquals(utc(2026, 12, 21, 13, 0), DigestSchedule.nextSlot('Weekly', utc(2026, 12, 14, 9, 0)));
        System.assertEquals(utc(2026, 12, 21, 13, 0), DigestSchedule.nextSlot('Weekly', utc(2026, 12, 19, 9, 0)));
        System.assertEquals(utc(2026, 12, 21, 13, 0), DigestSchedule.nextSlot('Weekly', utc(2026, 12, 20, 23, 0)));
        System.assertEquals(utc(2026, 12, 21, 13, 0), DigestSchedule.nextSlot('Weekly', utc(2026, 12, 15, 0, 0)));
    }

    @IsTest static void monthlyIsFirstOfNextMonth() {
        System.assertEquals(utc(2027, 1, 1, 13, 0), DigestSchedule.nextSlot('Monthly', utc(2026, 12, 14, 9, 0)));
        System.assertEquals(utc(2026, 2, 1, 13, 0), DigestSchedule.nextSlot('Monthly', utc(2026, 1, 31, 9, 0)));
        System.assertEquals(utc(2026, 2, 1, 13, 0), DigestSchedule.nextSlot('Monthly', utc(2026, 1, 1, 0, 0)));
    }

    @IsTest static void dayOfWeekHandlesDatesBeforeEpoch() {
        System.assertEquals(0, DigestSchedule.mondayBasedDayOfWeek(Date.newInstance(2026, 12, 14)));
        System.assertEquals(6, DigestSchedule.mondayBasedDayOfWeek(Date.newInstance(2026, 12, 20)));
        Integer d = DigestSchedule.mondayBasedDayOfWeek(Date.newInstance(1960, 1, 1));
        System.assert(d >= 0 && d <= 6);
    }

    @IsTest static void unknownCadenceThrows() {
        try {
            DigestSchedule.nextSlot('Hourly', Datetime.now());
            System.assert(false, 'expected exception');
        } catch (DigestSchedule.ScheduleException e) {
            System.assert(e.getMessage().contains('Hourly'));
        }
    }
}
