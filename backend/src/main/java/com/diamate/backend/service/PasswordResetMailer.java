package com.diamate.backend.service;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.mail.MailException;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionPhase;
import org.springframework.transaction.event.TransactionalEventListener;

import com.diamate.backend.entity.PasswordResetCode;

/** Emails the password reset code (SMTP server: spring.mail, MAIL_HOST). The code and the address are never logged. */
@Component
public class PasswordResetMailer {

    /** Published by PasswordResetService; handled only if its transaction commits. */
    public record CodeCreated(String email, String firstName, String code) {

        @Override
        public String toString() {
            return "CodeCreated"; // never the code
        }
    }

    private static final Logger log = LoggerFactory.getLogger(PasswordResetMailer.class);

    private final ObjectProvider<JavaMailSender> mailSender;
    private final String host;
    private final String from;

    public PasswordResetMailer(ObjectProvider<JavaMailSender> mailSender,
            @Value("${spring.mail.host:}") String host, @Value("${diamate.mail.from}") String from) {
        this.mailSender = mailSender;
        this.host = host;
        this.from = from;
    }

    /** False without MAIL_HOST: the rest of the backend works without a mail server. */
    public boolean isConfigured() {
        return !host.isBlank();
    }

    /** In its own thread: the app does not wait, and the response time does not tell whether a mail was sent. */
    @TransactionalEventListener(phase = TransactionPhase.AFTER_COMMIT)
    public void onCodeCreated(CodeCreated event) {
        Thread.ofVirtual().name("password-reset-mail").start(() -> send(event));
    }

    void send(CodeCreated event) {
        SimpleMailMessage message = new SimpleMailMessage();
        message.setFrom(from);
        message.setTo(event.email());
        message.setSubject("Your DiaMate password reset code");
        message.setText("""
                Hello %s,

                Your code to reset your DiaMate password is: %s

                It works once, for %d minutes. Do not share it with anyone.
                If you did not ask for it, ignore this email; your password stays the same.

                DiaMate
                """.formatted(event.firstName(), event.code(), PasswordResetCode.VALIDITY.toMinutes()));
        try {
            mailSender.getObject().send(message);
        } catch (MailException e) {
            // Only the type: the message of a mail error can contain the address.
            log.error("The password reset email could not be sent ({})", e.getClass().getSimpleName());
        }
    }
}
