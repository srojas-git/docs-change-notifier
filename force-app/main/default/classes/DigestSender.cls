/**
 * Delivery abstraction for a rendered digest. The prototype uses
 * LogOnlyDigestSender. A real implementation would call an email service
 * (for example a transactional email provider or Messaging.sendEmail) and throw
 * on delivery failure so the batch can record the log as Failed.
 */
public interface DigestSender {
    /** Deliver the digest or throw an exception describing why it could not be delivered. */
    void send(String recipientEmail, String subject, String htmlBody);
}
