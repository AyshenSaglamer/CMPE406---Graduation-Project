package com.diamate.backend.service;

import java.security.SecureRandom;
import java.time.Clock;
import java.time.Instant;
import java.util.Locale;
import java.util.Optional;

import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import com.diamate.backend.api.dto.request.ResetPasswordRequest;
import com.diamate.backend.entity.PasswordResetCode;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.repository.PasswordResetCodeRepository;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.PasswordPolicy;

/**
 * "Forgot password?" for patients and caregivers: a 6-digit code goes to the account's email address and, typed into
 * the app with a new password, replaces the forgotten one. Doctor and admin accounts are managed in the web panel
 * and get no code.
 *
 * Nothing here tells whether an email has an account: requestCode always ends the same way, and reset gives one
 * answer for an unknown email, a wrong code and an expired one. Unknown emails also cost one BCrypt run, like known ones.
 */
@Service
public class PasswordResetService {

    private static final int CODE_LIMIT = 1_000_000; // 6 digits

    private final UserRepository userRepository;
    private final PasswordResetCodeRepository codes;
    private final PasswordEncoder passwordEncoder;
    private final PasswordPolicy passwordPolicy;
    private final AuthSessionService sessions;
    private final AuditService auditService;
    private final PasswordResetMailer mailer;
    private final ApplicationEventPublisher events;
    private final Clock clock;
    private final SecureRandom random = new SecureRandom();
    private final String dummyCodeHash;

    public PasswordResetService(UserRepository userRepository, PasswordResetCodeRepository codes,
            PasswordEncoder passwordEncoder, PasswordPolicy passwordPolicy, AuthSessionService sessions,
            AuditService auditService, PasswordResetMailer mailer, ApplicationEventPublisher events, Clock clock) {
        this.userRepository = userRepository;
        this.codes = codes;
        this.passwordEncoder = passwordEncoder;
        this.passwordPolicy = passwordPolicy;
        this.sessions = sessions;
        this.auditService = auditService;
        this.mailer = mailer;
        this.events = events;
        this.clock = clock;
        this.dummyCodeHash = passwordEncoder.encode("dummy-code-for-timing");
    }

    /** Sends a code, at most one a minute and five a day per account; otherwise does nothing, without saying so. */
    @Transactional
    public void requestCode(String rawEmail) {
        // The same answer for every email, so it reveals nothing about an account.
        if (!mailer.isConfigured()) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                    "Password reset by email is not available on this server");
        }
        Instant now = clock.instant();
        String code = "%06d".formatted(random.nextInt(CODE_LIMIT));
        String codeHash = passwordEncoder.encode(code);

        Optional<User> found = findAccount(rawEmail);
        if (found.isEmpty()) {
            return;
        }
        User user = found.get();
        PasswordResetCode row = codes.findById(user.getId()).orElseGet(() -> new PasswordResetCode(user.getId()));
        if (!row.maySendAt(now)) {
            return;
        }
        row.send(codeHash, now);
        codes.save(row);
        auditService.passwordResetRequested(user.getId());
        // Sent after the commit (PasswordResetMailer), so a slow mail server holds neither the row lock nor the answer.
        events.publishEvent(new PasswordResetMailer.CodeCreated(user.getEmail(), user.getFirstName(), code));
    }

    /**
     * Sets the new password and closes every session of the user. A lock after wrong logins ends too: the owner of
     * the email address has just proved who they are.
     * noRollbackFor: a wrong code must be counted although the answer is an error.
     */
    @Transactional(noRollbackFor = InvalidFieldException.class)
    public void reset(ResetPasswordRequest request) {
        // First, because it says nothing about the account, and a refused password must not use up the code.
        try {
            passwordPolicy.check(request.newPassword(), request.email());
        } catch (InvalidFieldException e) {
            throw new InvalidFieldException("newPassword", e.getMessage());
        }

        Instant now = clock.instant();
        Optional<User> found = findAccount(request.email());
        Optional<PasswordResetCode> sent = found.flatMap(user -> codes.findById(user.getId()))
                .filter(row -> row.isUsableAt(now));
        if (sent.isEmpty()) {
            passwordEncoder.matches(request.code(), dummyCodeHash);
            throw wrongCode();
        }
        User user = found.get();
        if (!passwordEncoder.matches(request.code(), sent.get().getCodeHash())) {
            sent.get().recordWrongAttempt();
            auditService.passwordReset(user.getId(), false);
            throw wrongCode();
        }

        sent.get().markUsed();
        user.changePassword(passwordEncoder.encode(request.newPassword()));
        sessions.logoutAll(user.getId());
        auditService.passwordReset(user.getId(), true);
    }

    /** Locks the user's row, so parallel guesses are counted one after the other. */
    private Optional<User> findAccount(String rawEmail) {
        return userRepository.findByEmailForLogin(rawEmail.trim().toLowerCase(Locale.ROOT))
                .filter(User::hasLogin)
                .filter(User::isActive)
                .filter(user -> user.getRole() == Role.PATIENT || user.getRole() == Role.CAREGIVER);
    }

    private static InvalidFieldException wrongCode() {
        return new InvalidFieldException("code", "The code is wrong or has expired");
    }
}
