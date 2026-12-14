@IsTest
private class LogOnlyDigestSenderTest {
    @IsTest static void sendDoesNothingAndDoesNotThrow() {
        Test.startTest();
        new LogOnlyDigestSender().send('dana.rivera@example.com', 'Subject', '<p>Body</p>');
        Test.stopTest();
        System.assertEquals(0, Limits.getEmailInvocations());
    }
}
