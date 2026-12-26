package com.diamate.backend.entity;

import java.time.Duration;
import java.time.Instant;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** The latest password reset code sent to a user (password_reset_codes, V20). One row per user. */
@Entity
@Table(name = "password_reset_codes")
public class PasswordResetCode {

    public static final Duration VALIDITY = Duration.ofMinutes(15);
    public static final Duration MIN_INTERVAL = Duration.ofMinutes(1);
    public static final Duration WINDOW = Duration.ofDays(1);
    public static final int MAX_CODES_PER_WINDOW = 5;
    public static final int MAX_WRONG_ATTEMPTS = 5;

    @Id
    @Column(name = "user_id")
    private Long userId;

    @Column(name = "code_hash", length = 100)
    private String codeHash;

    @Column(name = "sent_at", nullable = false)
    private Instant sentAt;

    @Column(name = "expires_at", nullable = false)
    private Instant expiresAt;

    @Column(name = "failed_attempts", nullable = false)
    private int failedAttempts;

    @Column(name = "window_started_at", nullable = false)
    private Instant windowStartedAt;

    @Column(name = "codes_in_window", nullable = false)
    private int codesInWindow;

    protected PasswordResetCode() {
        // required by JPA
    }

    public PasswordResetCode(long userId) {
        this.userId = userId;
    }

    /** At most one code a minute and MAX_CODES_PER_WINDOW a day. */
    public boolean maySendAt(Instant now) {
        if (sentAt == null) {
            return true;
        }
        return !now.isBefore(sentAt.plus(MIN_INTERVAL))
                && (windowEndedAt(now) || codesInWindow < MAX_CODES_PER_WINDOW);
    }

    /** A new code; the one before it stops working. */
    public void send(String codeHash, Instant now) {
        if (windowStartedAt == null || windowEndedAt(now)) {
            this.windowStartedAt = now;
            this.codesInWindow = 0;
        }
        this.codesInWindow++;
        this.codeHash = codeHash;
        this.sentAt = now;
        this.expiresAt = now.plus(VALIDITY);
        this.failedAttempts = 0;
    }

    public boolean isUsableAt(Instant now) {
        return codeHash != null && now.isBefore(expiresAt) && failedAttempts < MAX_WRONG_ATTEMPTS;
    }

    public void recordWrongAttempt() {
        this.failedAttempts++;
    }

    /** A code works once. */
    public void markUsed() {
        this.codeHash = null;
    }

    public String getCodeHash() {
        return codeHash;
    }

    private boolean windowEndedAt(Instant now) {
        return !now.isBefore(windowStartedAt.plus(WINDOW));
    }
}
