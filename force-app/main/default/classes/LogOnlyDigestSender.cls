/**
 * Simulated sender: delivers nothing. The caller records the Digest_Log__c as
 * Sent with the rendered HTML, which is the only artifact of a "send" here.
 * A real implementation would send the email (see DigestSender).
 */
public with sharing class LogOnlyDigestSender implements DigestSender {
    public void send(String recipientEmail, String subject, String htmlBody) {
        // Intentionally empty: no email is sent in this prototype.
    }
}
