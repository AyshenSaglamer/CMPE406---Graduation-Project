package com.diamate.backend.service;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.Period;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.ChangePasswordRequest;
import com.diamate.backend.api.dto.request.CreateClinicianRequest;
import com.diamate.backend.api.dto.request.LoginRequest;
import com.diamate.backend.api.dto.request.RefreshRequest;
import com.diamate.backend.api.dto.request.RegisterRequest;
import com.diamate.backend.entity.AuthSession.RevokeReason;
import com.diamate.backend.api.dto.response.AdminUserResponse;
import com.diamate.backend.api.dto.response.AuthResponse;
import com.diamate.backend.api.dto.response.UserResponse;
import com.diamate.backend.entity.ClinicianProfile;
import com.diamate.backend.entity.DiabetesType;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.PatientProfile;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.exception.AccountDisabledException;
import com.diamate.backend.exception.AccountLockedException;
import com.diamate.backend.exception.EmailAlreadyRegisteredException;
import com.diamate.backend.exception.InvalidCredentialsException;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.InvalidRefreshTokenException;
import com.diamate.backend.exception.RegistrationNotAllowedException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.ClinicianProfileRepository;
import com.diamate.backend.repository.PatientProfileRepository;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.JwtService;
import com.diamate.backend.security.PasswordPolicy;
import com.diamate.backend.service.AuditService.LoginFailure;

@Service
public class AuthService {

    private static final String TOKEN_TYPE = "Bearer";

    // Younger users not by self-registration.
    static final int MIN_SELF_REGISTRATION_AGE = 16;

    // A birth date further back than this is a typing mistake (e.g. 1850 instead of 1985).
    static final int MAX_AGE_YEARS = 120;

    // Brute-force protection: after this many wrong passwords in a row the account is locked for LOCK_DURATION.
    static final int MAX_FAILED_LOGIN_ATTEMPTS = 5;
    static final Duration LOCK_DURATION = Duration.ofMinutes(15);

    private final UserRepository userRepository;
    private final PatientProfileRepository patientProfileRepository;
    private final ClinicianProfileRepository clinicianProfileRepository;
    private final PasswordEncoder passwordEncoder;
    private final PasswordPolicy passwordPolicy;
    private final JwtService jwtService;
    private final AuditService auditService;
    private final AuthSessionService sessions;
    private final Clock clock;

    // Checked against when the email is unknown, so that a login for an unknown email
    // takes as long as one with a wrong password (no timing hint about which emails exist).
    private final String dummyPasswordHash;

    // Constructor
    public AuthService(UserRepository userRepository, PatientProfileRepository patientProfileRepository,
            ClinicianProfileRepository clinicianProfileRepository, PasswordEncoder passwordEncoder,
            PasswordPolicy passwordPolicy, JwtService jwtService, AuditService auditService,
            AuthSessionService sessions, Clock clock) {
        this.userRepository = userRepository;
        this.patientProfileRepository = patientProfileRepository;
        this.clinicianProfileRepository = clinicianProfileRepository;
        this.passwordEncoder = passwordEncoder;
        this.passwordPolicy = passwordPolicy;
        this.jwtService = jwtService;
        this.auditService = auditService;
        this.sessions = sessions;
        this.clock = clock;
        this.dummyPasswordHash = passwordEncoder.encode("dummy-password-for-timing");
    }

    @Transactional // The entire method is a single operation. If an error occurs, the changes are rolled back.
    public UserResponse register(RegisterRequest request) {
        if (request.role() == Role.ADMIN) {
            throw new RegistrationNotAllowedException("ADMIN accounts cannot be self-registered");
        }
        // Doctors do not sign up themselves: an ADMIN opens their account (createClinician).
        if (request.role() == Role.CLINICIAN) {
            throw new RegistrationNotAllowedException("CLINICIAN accounts are created by an administrator");
        }
        if (ageOn(request.dateOfBirth(), LocalDate.now(clock)) < MIN_SELF_REGISTRATION_AGE) {
            throw new RegistrationNotAllowedException("You must be at least " + MIN_SELF_REGISTRATION_AGE + " years old to register");
        }
        if (request.dateOfBirth().isBefore(LocalDate.now(clock).minusYears(MAX_AGE_YEARS))) {
            throw new InvalidFieldException("dateOfBirth",
                    "Date of birth must not be more than " + MAX_AGE_YEARS + " years ago");
        }
        User saved = createAccount(request.firstName(), request.lastName(), request.dateOfBirth(), request.gender(),
                request.role(), request.email(), request.password());
        auditService.registered(saved.getId(), saved.getRole().name(), saved.isActive());
        return UserResponse.from(saved);
    }

    /**
     * POST /admin/clinicians (ADMIN only, enforced in AdminController): opens an active CLINICIAN account with the
     * temporary password the admin chose, and its clinician_profiles row. Birth date and gender stay empty. The audit
     * row names the admin as the actor and the new account as the entity.
     */
    @Transactional
    public AdminUserResponse createClinician(long adminId, CreateClinicianRequest request) {
        User saved = createAccount(request.firstName(), request.lastName(), null, null, Role.CLINICIAN,
                request.email(), request.password());
        auditService.clinicianCreated(adminId, saved.getId());
        return AdminUserResponse.from(saved);
    }

    /** Same rule as RegisterRequest's @Size, for a password that does not come through a request (the seed). */
    static final int MIN_PASSWORD_LENGTH = 8;

    /**
     * The first ADMIN of an empty installation (FirstAdminSeeder, from environment variables): active, password rules
     * as for any account, audited as ADMIN_SEEDED. Returns the new account's id.
     */
    @Transactional
    public long createFirstAdmin(String firstName, String lastName, String email, String password) {
        if (password.length() < MIN_PASSWORD_LENGTH) {
            throw new InvalidFieldException("password", "Password must be at least " + MIN_PASSWORD_LENGTH + " characters");
        }
        User saved = createAccount(firstName, lastName, null, null, Role.ADMIN, email, password);
        auditService.adminSeeded(saved.getId());
        return saved.getId();
    }

    /**
     * Shared by self-registration, the admin's clinician form and the first-admin seed: password rules, a unique normalized email, the user
     * row and the profile row its role needs. Every account starts active; an ADMIN can stop one with
     * PATCH /admin/users/{id}/status.
     */
    private User createAccount(String firstName, String lastName, LocalDate dateOfBirth, Gender gender, Role role,
            String rawEmail, String password) {
        // 72-byte limit, common passwords, password = email (400 with an error on the "password" field)
        passwordPolicy.check(password, rawEmail);

        String email = normalizeEmail(rawEmail);
        if (userRepository.existsByEmail(email)) {
            throw new EmailAlreadyRegisteredException();
        }

        User user = new User(firstName.trim(), lastName.trim(), dateOfBirth, gender, role, email,
                passwordEncoder.encode(password));
        User saved;
        try {
        	/**
        	 * It writes the user to the database and commits immediately. A standard save could have been deferred (postponed until the end of the transaction).
        	 * hits the unique index here and becomes a 409 instead of a 500.
        	 */
            saved = userRepository.saveAndFlush(user);
        } catch (DataIntegrityViolationException e) {
            // Only a duplicate email is a 409; any other database error is a bug and must not be reported as one.
            if (DatabaseErrors.isUniqueViolation(e)) {
                throw new EmailAlreadyRegisteredException();
            }
            throw e;
        }

        /**
         * Every patient log table points to patient_profiles, so a patient without this row could not save any data.
         * diabetes_type is required by the database but not asked at registration: OTHER until the patient sets it.
         * Same transaction as the user: if this fails, the user is not saved either.
         */
        if (saved.getRole() == Role.PATIENT) {
            patientProfileRepository.save(new PatientProfile(saved.getId(), DiabetesType.OTHER));
        }
        // Same for clinicians: treatment plans, prescriptions and recommendations point to clinician_profiles.
        if (saved.getRole() == Role.CLINICIAN) {
            clinicianProfileRepository.save(new ClinicianProfile(saved.getId()));
        }
        return saved;
    }

    /**
     * noRollbackFor: these exceptions are the normal answer to a bad login. What was written before them
     * (the failed-login counter, the lock, the audit rows) must be committed, not rolled back.
     */
    @Transactional(noRollbackFor = { InvalidCredentialsException.class, AccountLockedException.class,
            AccountDisabledException.class })
    public AuthResponse login(LoginRequest request) {
        Instant now = clock.instant();
        
        // Row lock until the end of this transaction: the lock check, the counter and the reset are one step per account.
        // filter(hasLogin): a dependent (no email, no password, V12) is never found by an email; filtered anyway, so
        // such a record is an unknown login even if the data were wrong. The database also refuses its session.
        Optional<User> found = userRepository.findByEmailForLogin(normalizeEmail(request.email()))
                .filter(User::hasLogin);
        if (found.isEmpty()) {
            passwordEncoder.matches(request.password(), dummyPasswordHash);
            auditService.loginFailed(null, LoginFailure.UNKNOWN_EMAIL);
            throw new InvalidCredentialsException();
        }

        User user = found.get();
        // While locked, the password is not even checked: a correct guess during the lock must not get in.
        if (user.isLockedAt(now)) {
            auditService.loginFailed(user.getId(), LoginFailure.ACCOUNT_LOCKED);
            throw new AccountLockedException(Duration.between(now, user.getLockedUntil()));
        }
        if (!passwordEncoder.matches(request.password(), user.getPasswordHash())) {
            auditService.loginFailed(user.getId(), LoginFailure.WRONG_PASSWORD);
            countWrongPassword(user.getId(), now);
            throw new InvalidCredentialsException();
        }
        // Checked only after the password, so the account state is not revealed to someone without the password.
        if (!user.isActive()) {
            auditService.loginFailed(user.getId(), LoginFailure.ACCOUNT_DISABLED);
            throw new AccountDisabledException();
        }

        // The entity is managed inside the transaction: these changes are written with an UPDATE on commit.
        user.recordSuccessfulLogin(now);
        auditService.loginSucceeded(user.getId());

        return tokens(user, sessions.open(user.getId()));
    }

    /**
     * New access and refresh tokens for an open session; the refresh token sent here stops working. A refresh token
     * that was already replaced closes its session (somebody else has a copy) and is audited.
     * noRollbackFor: closing the session must be committed although the answer is a 401.
     */
    @Transactional(noRollbackFor = InvalidRefreshTokenException.class)
    public AuthResponse refresh(RefreshRequest request) {
        return switch (sessions.find(request.refreshToken())) {
            case AuthSessionService.Lookup.Open open -> {
                Optional<User> user = userRepository.findById(open.session().getUserId())
                        .filter(User::isActive).filter(User::hasLogin);
                if (user.isEmpty()) {
                    sessions.revoke(open.session(), RevokeReason.ACCOUNT_DISABLED);
                    throw new InvalidRefreshTokenException();
                }
                yield tokens(user.get(), sessions.rotate(open.session()));
            }
            case AuthSessionService.Lookup.Reused reused -> {
                auditService.refreshTokenReused(reused.session().getUserId(), reused.session().getId());
                throw new InvalidRefreshTokenException();
            }
            case AuthSessionService.Lookup.Invalid invalid -> throw new InvalidRefreshTokenException();
        };
    }

    /**
     * Ends the session of the token: the access token and the refresh token stop working at once (other devices of
     * the same user stay logged in). Calling it again does nothing.
     */
    @Transactional
    public void logout(long userId, UUID sessionId) {
        if (sessions.logout(userId, sessionId)) {
            auditService.loggedOut(userId, sessionId);
        }
    }

    /**
     * The user's own password. The current one is asked again, so an unlocked phone or a stolen access token is not
     * enough to take the account over; wrong ones count towards the same lock as wrong logins. A wrong current
     * password is a 400 on its field, not a 401: the app takes a 401 for an ended session.
     * Afterwards only this session stays open: whoever knew the old password is logged out everywhere.
     */
    @Transactional(noRollbackFor = { InvalidFieldException.class, AccountLockedException.class })
    public void changePassword(long userId, UUID sessionId, ChangePasswordRequest request) {
        Instant now = clock.instant();
        User user = userRepository.findByIdForUpdate(userId)
                .filter(User::hasLogin)
                .orElseThrow(() -> new ResourceNotFoundException("User not found"));
        if (user.isLockedAt(now)) {
            throw new AccountLockedException(Duration.between(now, user.getLockedUntil()));
        }
        if (!passwordEncoder.matches(request.currentPassword(), user.getPasswordHash())) {
            auditService.passwordChanged(userId, false);
            countWrongPassword(userId, now);
            throw new InvalidFieldException("currentPassword", "The current password is wrong");
        }
        if (request.newPassword().equals(request.currentPassword())) {
            throw new InvalidFieldException("newPassword", "Choose a password different from the current one");
        }
        try {
            passwordPolicy.check(request.newPassword(), user.getEmail());
        } catch (InvalidFieldException e) {
            // The policy names registration's field; here the field is called newPassword.
            throw new InvalidFieldException("newPassword", e.getMessage());
        }

        user.changePassword(passwordEncoder.encode(request.newPassword()));
        sessions.logoutOthers(userId, sessionId);
        auditService.passwordChanged(userId, true);
    }

    /** One more wrong password in a row; the last allowed one locks the account and is answered with the lock. */
    private void countWrongPassword(long userId, Instant now) {
        userRepository.incrementFailedLoginAttempts(userId);
        if (userRepository.findFailedLoginAttempts(userId) >= MAX_FAILED_LOGIN_ATTEMPTS) {
            Instant lockedUntil = now.plus(LOCK_DURATION);
            userRepository.lockAccount(userId, lockedUntil);
            auditService.accountLocked(userId, lockedUntil);
            throw new AccountLockedException(LOCK_DURATION);
        }
    }

    private AuthResponse tokens(User user, AuthSessionService.Issued session) {
        String accessToken = jwtService.generateToken(user, session.sessionId());
        return new AuthResponse(accessToken, TOKEN_TYPE, jwtService.getExpirationSeconds(), session.refreshToken(),
                jwtService.getRefreshExpirationSeconds(), UserResponse.from(user));
    }

    /**
     * We don't simply calculate (current year - birth year) that would be incorrect.
     * Someone born in 2010 is still 15 in January 2026 (with a birthday in May).
     */
    private static int ageOn(LocalDate dateOfBirth, LocalDate today) {
        return Period.between(dateOfBirth, today).getYears();
    }
    
    /**
     * trim(): removes leading and trailing whitespace.
     * toLowerCase(Locale.ROOT): converts everything to lowercase.
     * Locale.ROOT: with a Turkish locale, "I".toLowerCase() would give a dotless "ı".
     */
    private static String normalizeEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }
    
}