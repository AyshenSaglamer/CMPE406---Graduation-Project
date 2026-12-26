package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.assertj.core.groups.Tuple.tuple;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import java.sql.SQLException;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Optional;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import jakarta.persistence.LockModeType;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.api.dto.request.CreateClinicianRequest;
import com.diamate.backend.api.dto.request.ChangePasswordRequest;
import com.diamate.backend.api.dto.request.LoginRequest;
import com.diamate.backend.api.dto.request.RefreshRequest;
import com.diamate.backend.api.dto.request.RegisterRequest;
import com.diamate.backend.api.dto.response.AdminUserResponse;
import com.diamate.backend.api.dto.response.AuthResponse;
import com.diamate.backend.api.dto.response.UserResponse;
import com.diamate.backend.entity.AuthSession;
import com.diamate.backend.entity.ClinicianProfile;
import com.diamate.backend.entity.DiabetesType;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.PatientProfile;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.exception.AccountDisabledException;
import com.diamate.backend.exception.AccountLockedException;
import com.diamate.backend.exception.EmailAlreadyRegisteredException;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.InvalidCredentialsException;
import com.diamate.backend.exception.InvalidRefreshTokenException;
import com.diamate.backend.exception.RegistrationNotAllowedException;
import com.diamate.backend.repository.ClinicianProfileRepository;
import com.diamate.backend.repository.PatientProfileRepository;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.JwtService;
import com.diamate.backend.security.PasswordPolicy;
import com.diamate.backend.service.AuditService.LoginFailure;

/**
 * Unit tests: no Spring context and no database. The repository and JwtService are Mockito mocks;
 * the password encoder is a real BCrypt encoder (cost 4 instead of 10, to keep the tests fast).
 * "Today" is fixed to 2026-10-03 so the minimum-age rule can be tested exactly on the birthday boundary.
 * PasswordPolicy is the real one; the audit service is a mock (what it writes is tested in AuditServiceTest).
 */
@ExtendWith(MockitoExtension.class)
class AuthServiceTest {

    private static final String PATIENT_EMAIL = "patient01@diamate.example";
    private static final String RIGHT_PASSWORD = "RightPass1";
    private static final LocalDate TODAY = LocalDate.of(2026, 10, 3);
    private static final LocalDate ADULT_BIRTH_DATE = LocalDate.of(2000, 1, 15);
    private static final Instant NOW = TODAY.atStartOfDay(ZoneId.of("UTC")).toInstant();
    private static final UUID SESSION_ID = UUID.fromString("7d5e2a1c-0b9f-4c6e-8a3d-2f1b0c9e8d7a");

    @Mock
    private UserRepository userRepository;

    @Mock
    private PatientProfileRepository patientProfileRepository;

    @Mock
    private ClinicianProfileRepository clinicianProfileRepository;

    @Mock
    private JwtService jwtService;

    @Mock
    private AuditService auditService;

    @Mock
    private AuthSessionService sessions;

    private final PasswordEncoder passwordEncoder = new BCryptPasswordEncoder(4);

    private AuthService authService;

    @BeforeEach
    void setUp() {
        Clock fixedClock = Clock.fixed(NOW, ZoneId.of("UTC"));
        authService = new AuthService(userRepository, patientProfileRepository, clinicianProfileRepository,
                passwordEncoder, new PasswordPolicy(), jwtService, auditService, sessions, fixedClock);
    }

    // ---------- register ----------

    @Test
    void registerSavesNormalizedUserWithHashedPassword() {
        when(userRepository.existsByEmail("melih@example.com")).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> withId(invocation.getArgument(0), 42L));

        UserResponse response = authService.register(
                register("  Melih ", " Kocabıyık ", "  Melih@Example.COM ", Role.PATIENT, ADULT_BIRTH_DATE));

        ArgumentCaptor<User> saved = ArgumentCaptor.forClass(User.class);
        verify(userRepository).saveAndFlush(saved.capture());
        assertThat(saved.getValue().getEmail()).isEqualTo("melih@example.com");
        assertThat(saved.getValue().getFirstName()).isEqualTo("Melih");
        assertThat(saved.getValue().getLastName()).isEqualTo("Kocabıyık");
        assertThat(saved.getValue().getDateOfBirth()).isEqualTo(ADULT_BIRTH_DATE);
        assertThat(saved.getValue().getGender()).isEqualTo(Gender.MALE);
        assertThat(saved.getValue().getPasswordHash()).startsWith("$2a$").isNotEqualTo("Secret123");
        assertThat(passwordEncoder.matches("Secret123", saved.getValue().getPasswordHash())).isTrue();
        assertThat(saved.getValue().isActive()).isTrue();
        assertThat(response).isEqualTo(new UserResponse(42L, "Melih", "Kocabıyık", Role.PATIENT, "melih@example.com"));
    }

    @Test
    void registeringAPatientAlsoCreatesTheirPatientProfile() {
        when(userRepository.existsByEmail(anyString())).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> withId(invocation.getArgument(0), 42L));

        authService.register(register("Ayşe", "Yılmaz", "ayse@example.com", Role.PATIENT, ADULT_BIRTH_DATE));

        // Without this row the patient could not save any glucose / insulin / meal / activity log.
        ArgumentCaptor<PatientProfile> profile = ArgumentCaptor.forClass(PatientProfile.class);
        verify(patientProfileRepository).save(profile.capture());
        assertThat(profile.getValue().getUserId()).isEqualTo(42L);
        assertThat(profile.getValue().getDiabetesType()).isEqualTo(DiabetesType.OTHER);
        verifyNoInteractions(clinicianProfileRepository);
    }

    @Test
    void registerRejectsClinicianWithoutTouchingTheDatabase() {
        // Doctors do not sign up themselves: an ADMIN creates their account (createClinician).
        assertThatThrownBy(() -> authService.register(
                register("Dr", "Test", "dr@example.com", Role.CLINICIAN, ADULT_BIRTH_DATE)))
                .isInstanceOf(RegistrationNotAllowedException.class);

        verifyNoInteractions(userRepository, clinicianProfileRepository, auditService);
    }

    @Test
    void everySelfRegisteredRoleStartsActive() {
        when(userRepository.existsByEmail(anyString())).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> withId(invocation.getArgument(0), 43L));

        authService.register(register("Ayşe", "Yılmaz", "ayse@example.com", Role.PATIENT, ADULT_BIRTH_DATE));
        authService.register(register("Care", "Giver", "care@example.com", Role.CAREGIVER, ADULT_BIRTH_DATE));

        ArgumentCaptor<User> saved = ArgumentCaptor.forClass(User.class);
        verify(userRepository, times(2)).saveAndFlush(saved.capture());
        assertThat(saved.getAllValues()).extracting(User::getRole, User::isActive).containsExactly(
                tuple(Role.PATIENT, true),
                tuple(Role.CAREGIVER, true));
    }

    // ---------- createClinician (ADMIN) ----------

    @Test
    void createClinicianSavesAnActiveClinicianWithProfileAndAudit() {
        when(userRepository.existsByEmail("dr.ayse@example.com")).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> withId(invocation.getArgument(0), 43L));

        AdminUserResponse response = authService.createClinician(7L,
                new CreateClinicianRequest(" Ayşe ", " Demir ", " Dr.Ayse@Example.COM ", "TempPass42"));

        ArgumentCaptor<User> saved = ArgumentCaptor.forClass(User.class);
        verify(userRepository).saveAndFlush(saved.capture());
        User user = saved.getValue();
        assertThat(user.getRole()).isEqualTo(Role.CLINICIAN);
        assertThat(user.isActive()).isTrue();
        assertThat(user.getFirstName()).isEqualTo("Ayşe");
        assertThat(user.getLastName()).isEqualTo("Demir");
        assertThat(user.getEmail()).isEqualTo("dr.ayse@example.com");
        assertThat(passwordEncoder.matches("TempPass42", user.getPasswordHash())).isTrue();
        // Not asked by the admin form: the doctor's birth date and gender stay empty.
        assertThat(user.getDateOfBirth()).isNull();
        assertThat(user.getGender()).isNull();

        ArgumentCaptor<ClinicianProfile> profile = ArgumentCaptor.forClass(ClinicianProfile.class);
        verify(clinicianProfileRepository).save(profile.capture());
        assertThat(profile.getValue().getUserId()).isEqualTo(43L);
        verifyNoInteractions(patientProfileRepository);
        // The admin is the actor of the audit row; the new account is its entity.
        verify(auditService).clinicianCreated(7L, 43L);
        assertThat(response.id()).isEqualTo(43L);
        assertThat(response.role()).isEqualTo(Role.CLINICIAN);
    }

    // ---------- createFirstAdmin (startup seed) ----------

    @Test
    void theFirstAdminIsAnActiveAdminAndAudited() {
        when(userRepository.existsByEmail("admin@example.com")).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> withId(invocation.getArgument(0), 1L));

        authService.createFirstAdmin("DiaMate", "Admin", "Admin@Example.com", "Admin-Pass-8421");

        ArgumentCaptor<User> saved = ArgumentCaptor.forClass(User.class);
        verify(userRepository).saveAndFlush(saved.capture());
        assertThat(saved.getValue().getRole()).isEqualTo(Role.ADMIN);
        assertThat(saved.getValue().isActive()).isTrue();
        assertThat(saved.getValue().getEmail()).isEqualTo("admin@example.com");
        assertThat(passwordEncoder.matches("Admin-Pass-8421", saved.getValue().getPasswordHash())).isTrue();
        verifyNoInteractions(patientProfileRepository, clinicianProfileRepository);
        verify(auditService).adminSeeded(1L);
    }

    @Test
    void theFirstAdminFollowsThePasswordPolicy() {
        assertThatThrownBy(() -> authService.createFirstAdmin("DiaMate", "Admin", "admin@example.com", "password"))
                .isInstanceOf(InvalidFieldException.class);
        // No request validation runs for an environment variable, so the length rule is checked here too.
        assertThatThrownBy(() -> authService.createFirstAdmin("DiaMate", "Admin", "admin@example.com", "Ab-12"))
                .isInstanceOf(InvalidFieldException.class).hasMessageContaining("8");
        verifyNoInteractions(userRepository, auditService);
    }

    @Test
    void createClinicianRejectsATakenEmail() {
        when(userRepository.existsByEmail("taken@example.com")).thenReturn(true);

        assertThatThrownBy(() -> authService.createClinician(7L,
                new CreateClinicianRequest("Dr", "Test", "TAKEN@example.com", "TempPass42")))
                .isInstanceOf(EmailAlreadyRegisteredException.class);
        verify(userRepository, never()).saveAndFlush(any());
        verifyNoInteractions(auditService);
    }

    @Test
    void createClinicianAppliesThePasswordPolicy() {
        // The temporary password follows the same rules as any password (here: equal to the email).
        assertThatThrownBy(() -> authService.createClinician(7L,
                new CreateClinicianRequest("Dr", "Test", "dr@example.com", "dr@example.com")))
                .isInstanceOf(InvalidFieldException.class);
        verifyNoInteractions(userRepository, auditService);
    }

    @Test
    void aDisabledClinicianWhoNeverLoggedInGetsTheGeneralMessage() {
        User disabled = clinician(false, null);
        when(userRepository.findByEmailForLogin("dr@example.com")).thenReturn(Optional.of(disabled));

        assertThatThrownBy(() -> authService.login(new LoginRequest("dr@example.com", RIGHT_PASSWORD)))
                .isInstanceOf(AccountDisabledException.class)
                .hasMessage("Account is disabled");
        verify(auditService).loginFailed(43L, LoginFailure.ACCOUNT_DISABLED);
        verifyNoInteractions(jwtService);
    }

    @Test
    void aClinicianStoppedAfterUsingTheAppGetsTheGeneralMessage() {
        when(userRepository.findByEmailForLogin("dr@example.com")).thenReturn(Optional.of(clinician(false, NOW.minusSeconds(86400))));

        assertThatThrownBy(() -> authService.login(new LoginRequest("dr@example.com", RIGHT_PASSWORD)))
                .isInstanceOf(AccountDisabledException.class)
                .hasMessage("Account is disabled");
    }

    @Test
    void registeringACaregiverCreatesNoProfile() {
        when(userRepository.existsByEmail(anyString())).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> withId(invocation.getArgument(0), 44L));

        authService.register(register("Care", "Giver", "care@example.com", Role.CAREGIVER, ADULT_BIRTH_DATE));

        verifyNoInteractions(patientProfileRepository, clinicianProfileRepository);
    }

    @Test
    void registerAcceptsSomeoneTurning16Today() {
        when(userRepository.existsByEmail(anyString())).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> withId(invocation.getArgument(0), 43L));

        UserResponse response = authService.register(
                register("Deniz", "Yılmaz", "deniz@example.com", Role.PATIENT, TODAY.minusYears(16)));

        assertThat(response.id()).isEqualTo(43L);
    }

    @Test
    void registerRejectsSomeoneTurning16TomorrowWithoutTouchingTheDatabase() {
        assertThatThrownBy(() -> authService.register(
                register("Deniz", "Yılmaz", "deniz@example.com", Role.PATIENT, TODAY.minusYears(16).plusDays(1))))
                .isInstanceOf(RegistrationNotAllowedException.class)
                .hasMessage("You must be at least 16 years old to register");

        verifyNoInteractions(userRepository);
    }

    @Test
    void minimumAgeAppliesToEveryRole() {
        LocalDate fifteenYearsOld = TODAY.minusYears(15);
        for (Role role : new Role[] { Role.PATIENT, Role.CAREGIVER }) {
            assertThatThrownBy(() -> authService.register(
                    register("Young", "User", "young@example.com", role, fifteenYearsOld)))
                    .isInstanceOf(RegistrationNotAllowedException.class);
        }
        verifyNoInteractions(userRepository);
    }

    @Test
    void registerRejectsAdminWithoutTouchingTheDatabase() {
        assertThatThrownBy(() -> authService.register(
                register("X", "Y", "x@example.com", Role.ADMIN, ADULT_BIRTH_DATE)))
                .isInstanceOf(RegistrationNotAllowedException.class);

        verifyNoInteractions(userRepository);
    }

    @Test
    void registerRejectsAlreadyRegisteredEmailIgnoringCase() {
        when(userRepository.existsByEmail("taken@example.com")).thenReturn(true);

        assertThatThrownBy(() -> authService.register(
                register("X", "Y", "TAKEN@example.com", Role.CAREGIVER, ADULT_BIRTH_DATE)))
                .isInstanceOf(EmailAlreadyRegisteredException.class);

        verify(userRepository, never()).saveAndFlush(any());
    }

    @Test
    void registerTurnsUniqueIndexViolationIntoEmailAlreadyRegistered() {
        // Two simultaneous registrations: both pass existsByEmail, the database rejects the second insert.
        when(userRepository.existsByEmail(anyString())).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenThrow(new DataIntegrityViolationException("duplicate key", new SQLException("duplicate key value violates unique constraint", "23505")));

        assertThatThrownBy(() -> authService.register(
                register("X", "Y", "race@example.com", Role.CAREGIVER, ADULT_BIRTH_DATE)))
                .isInstanceOf(EmailAlreadyRegisteredException.class);
        verifyNoInteractions(patientProfileRepository);
    }

    @Test
    void otherDatabaseErrorsAreNotReportedAsATakenEmail() {
        when(userRepository.existsByEmail(anyString())).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenThrow(new DataIntegrityViolationException("check violation", new SQLException("new row violates check constraint", "23514")));

        assertThatThrownBy(() -> authService.register(
                register("X", "Y", "x@example.com", Role.CAREGIVER, ADULT_BIRTH_DATE)))
                .isInstanceOf(DataIntegrityViolationException.class); // a bug: 500 + server log, not a misleading 409
    }

    @Test
    void birthDateMoreThan120YearsAgoIsATypingMistake() {
        assertThatThrownBy(() -> authService.register(
                register("Old", "Timer", "old@example.com", Role.PATIENT, LocalDate.of(1850, 1, 1))))
                .isInstanceOf(InvalidFieldException.class)
                .hasMessage("Date of birth must not be more than 120 years ago")
                .satisfies(e -> assertThat(((InvalidFieldException) e).getField()).isEqualTo("dateOfBirth"));
        verifyNoInteractions(userRepository);

        when(userRepository.existsByEmail(anyString())).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> withId(invocation.getArgument(0), 45L));
        assertThat(authService.register(
                register("Very", "Old", "old2@example.com", Role.PATIENT, TODAY.minusYears(120))).id()).isEqualTo(45L);
    }

    @Test
    void registerRejectsACommonPasswordOnThePasswordField() {
        assertThatThrownBy(() -> authService.register(new RegisterRequest("Ayşe", "Yılmaz", ADULT_BIRTH_DATE, Gender.FEMALE, Role.PATIENT, "ayse@example.com", "Password123")))
                .isInstanceOf(InvalidFieldException.class)
                .hasMessage("This password is too common. Choose a less predictable one")
                .satisfies(e -> assertThat(((InvalidFieldException) e).getField()).isEqualTo("password"));

        verifyNoInteractions(userRepository);
    }

    // ---------- login ----------

    @Test
    void loginReturnsTokenAndRecordsLastLogin() {
        User patient = patient(true);
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.of(patient));
        when(sessions.open(5L)).thenReturn(new AuthSessionService.Issued(SESSION_ID, "refresh-1"));
        when(jwtService.generateToken(patient, SESSION_ID)).thenReturn("test-token");
        when(jwtService.getExpirationSeconds()).thenReturn(3600L);
        when(jwtService.getRefreshExpirationSeconds()).thenReturn(2592000L);

        AuthResponse response = authService.login(new LoginRequest(" PATIENT01@DIAMATE.EXAMPLE ", RIGHT_PASSWORD));

        assertThat(response.accessToken()).isEqualTo("test-token");
        assertThat(response.tokenType()).isEqualTo("Bearer");
        assertThat(response.expiresIn()).isEqualTo(3600L);
        assertThat(response.refreshToken()).isEqualTo("refresh-1");
        assertThat(response.refreshExpiresIn()).isEqualTo(2592000L);
        assertThat(response.user()).isEqualTo(new UserResponse(5L, "Demo Patient", "01", Role.PATIENT, PATIENT_EMAIL));
        assertThat(patient.getLastLoginAt()).isEqualTo(NOW);
        verify(auditService).loginSucceeded(5L);
    }

    @Test
    void loginWithUnknownEmailFailsWithGenericMessage() {
        when(userRepository.findByEmailForLogin("nobody@example.com")).thenReturn(Optional.empty());

        assertThatThrownBy(() -> authService.login(new LoginRequest("nobody@example.com", RIGHT_PASSWORD)))
                .isInstanceOf(InvalidCredentialsException.class)
                .hasMessage("Invalid email or password");
        verifyNoInteractions(jwtService);
        verify(auditService).loginFailed(null, LoginFailure.UNKNOWN_EMAIL); // no account, so no user id
    }

    @Test
    void loginWithWrongPasswordFailsWithTheSameGenericMessage() {
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.of(patient(true)));

        assertThatThrownBy(() -> authService.login(new LoginRequest(PATIENT_EMAIL, "WrongPass1")))
                .isInstanceOf(InvalidCredentialsException.class)
                .hasMessage("Invalid email or password");
        verifyNoInteractions(jwtService);
    }

    @Test
    void loginDoesNotRevealDisabledAccountWithoutTheRightPassword() {
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.of(patient(false)));

        assertThatThrownBy(() -> authService.login(new LoginRequest(PATIENT_EMAIL, "WrongPass1")))
                .isInstanceOf(InvalidCredentialsException.class);
    }

    @Test
    void wrongPasswordIsCountedAndAudited() {
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.of(patient(true)));
        when(userRepository.findFailedLoginAttempts(5L)).thenReturn(3);

        assertThatThrownBy(() -> authService.login(new LoginRequest(PATIENT_EMAIL, "WrongPass1")))
                .isInstanceOf(InvalidCredentialsException.class);

        verify(userRepository).incrementFailedLoginAttempts(5L);
        verify(userRepository, never()).lockAccount(anyLong(), any());
        verify(auditService).loginFailed(5L, LoginFailure.WRONG_PASSWORD);
    }

    @Test
    void fifthWrongPasswordInARowLocksTheAccountFor15Minutes() {
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.of(patient(true)));
        when(userRepository.findFailedLoginAttempts(5L)).thenReturn(AuthService.MAX_FAILED_LOGIN_ATTEMPTS);

        assertThatThrownBy(() -> authService.login(new LoginRequest(PATIENT_EMAIL, "WrongPass1")))
                .isInstanceOf(AccountLockedException.class)
                .hasMessage("Too many failed login attempts. Try again in 15 minutes.");

        verify(userRepository).lockAccount(5L, NOW.plus(Duration.ofMinutes(15)));
        verify(auditService).accountLocked(5L, NOW.plus(Duration.ofMinutes(15)));
        verifyNoInteractions(jwtService);
    }

    @Test
    void lockedAccountIsRefusedEvenWithTheRightPassword() {
        User locked = patient(true);
        ReflectionTestUtils.setField(locked, "lockedUntil", NOW.plus(Duration.ofMinutes(10)));
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.of(locked));

        assertThatThrownBy(() -> authService.login(new LoginRequest(PATIENT_EMAIL, RIGHT_PASSWORD)))
                .isInstanceOf(AccountLockedException.class)
                .hasMessage("Too many failed login attempts. Try again in 10 minutes.")
                .satisfies(e -> assertThat(((AccountLockedException) e).getRetryAfter()).isEqualTo(Duration.ofMinutes(10)));

        verify(userRepository, never()).incrementFailedLoginAttempts(anyLong()); // a refused attempt is not counted again
        verify(auditService).loginFailed(5L, LoginFailure.ACCOUNT_LOCKED);
        verifyNoInteractions(jwtService);
        assertThat(locked.getLastLoginAt()).isNull();
    }

    @Test
    void afterTheLockEndsTheRightPasswordWorksAndClearsTheCounter() {
        User wasLocked = patient(true);
        ReflectionTestUtils.setField(wasLocked, "lockedUntil", NOW.minusSeconds(1));
        ReflectionTestUtils.setField(wasLocked, "failedLoginAttempts", 2);
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.of(wasLocked));
        when(sessions.open(5L)).thenReturn(new AuthSessionService.Issued(SESSION_ID, "refresh-1"));
        when(jwtService.generateToken(wasLocked, SESSION_ID)).thenReturn("test-token");

        authService.login(new LoginRequest(PATIENT_EMAIL, RIGHT_PASSWORD));

        assertThat(wasLocked.getFailedLoginAttempts()).isZero();
        assertThat(wasLocked.getLockedUntil()).isNull();
        assertThat(wasLocked.getLastLoginAt()).isEqualTo(NOW);
    }

    @Test
    void loginRejectsDisabledAccountWithTheRightPassword() {
        User disabled = patient(false);
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.of(disabled));

        assertThatThrownBy(() -> authService.login(new LoginRequest(PATIENT_EMAIL, RIGHT_PASSWORD)))
                .isInstanceOf(AccountDisabledException.class);
        assertThat(disabled.getLastLoginAt()).isNull();
        verifyNoInteractions(jwtService);
        verify(auditService).loginFailed(5L, LoginFailure.ACCOUNT_DISABLED);
    }

    @Test
    void loginLoadsTheAccountWithARowLockSoParallelGuessesCannotPassTheLimit() throws Exception {
        when(userRepository.findByEmailForLogin(PATIENT_EMAIL)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> authService.login(new LoginRequest(" Patient01@DiaMate.example ", "WrongPass1")))
                .isInstanceOf(InvalidCredentialsException.class);

        verify(userRepository).findByEmailForLogin(PATIENT_EMAIL);
        verify(userRepository, never()).findByEmail(anyString());
        // SELECT ... FOR UPDATE: without it, parallel wrong passwords all read "not locked" (12 of 60 got through).
        Lock lock = UserRepository.class.getMethod("findByEmailForLogin", String.class).getAnnotation(Lock.class);
        assertThat(lock).isNotNull();
        assertThat(lock.value()).isEqualTo(LockModeType.PESSIMISTIC_WRITE);
    }

    // ---------- change password ----------

    @Test
    void changePasswordStoresTheNewHashAndClosesTheOtherSessions() {
        User patient = patient(true);
        ReflectionTestUtils.setField(patient, "failedLoginAttempts", 3);
        when(userRepository.findByIdForUpdate(5L)).thenReturn(Optional.of(patient));

        authService.changePassword(5L, SESSION_ID, new ChangePasswordRequest(RIGHT_PASSWORD, "Brand-New-77"));

        assertThat(passwordEncoder.matches("Brand-New-77", patient.getPasswordHash())).isTrue();
        assertThat(patient.getFailedLoginAttempts()).isZero();
        verify(sessions).logoutOthers(5L, SESSION_ID);
        verify(auditService).passwordChanged(5L, true);
    }

    @Test
    void aWrongCurrentPasswordChangesNothingAndCountsTowardsTheLock() {
        User patient = patient(true);
        String oldHash = patient.getPasswordHash();
        when(userRepository.findByIdForUpdate(5L)).thenReturn(Optional.of(patient));
        when(userRepository.findFailedLoginAttempts(5L)).thenReturn(4).thenReturn(5);
        ChangePasswordRequest wrong = new ChangePasswordRequest("WrongPass1", "Brand-New-77");

        assertThatThrownBy(() -> authService.changePassword(5L, SESSION_ID, wrong))
                .isInstanceOfSatisfying(InvalidFieldException.class,
                        e -> assertThat(e.getField()).isEqualTo("currentPassword"));
        // The 5th wrong one in a row locks the account, as at login.
        assertThatThrownBy(() -> authService.changePassword(5L, SESSION_ID, wrong))
                .isInstanceOf(AccountLockedException.class);

        verify(userRepository, times(2)).incrementFailedLoginAttempts(5L);
        verify(userRepository).lockAccount(5L, NOW.plus(AuthService.LOCK_DURATION));
        verify(auditService, times(2)).passwordChanged(5L, false);
        assertThat(patient.getPasswordHash()).isEqualTo(oldHash);
        verifyNoInteractions(sessions);
    }

    @Test
    void aLockedAccountCannotChangeThePasswordEvenWithTheRightOne() {
        User patient = patient(true);
        ReflectionTestUtils.setField(patient, "lockedUntil", NOW.plusSeconds(60));
        when(userRepository.findByIdForUpdate(5L)).thenReturn(Optional.of(patient));

        assertThatThrownBy(() -> authService.changePassword(5L, SESSION_ID,
                new ChangePasswordRequest(RIGHT_PASSWORD, "Brand-New-77")))
                .isInstanceOf(AccountLockedException.class);
        verifyNoInteractions(sessions, auditService);
    }

    @Test
    void theNewPasswordFollowsTheRegistrationRulesAndMustBeDifferent() {
        when(userRepository.findByIdForUpdate(5L)).thenReturn(Optional.of(patient(true)));

        for (String refused : new String[] { RIGHT_PASSWORD, PATIENT_EMAIL, "x".repeat(73) }) {
            assertThatThrownBy(() -> authService.changePassword(5L, SESSION_ID,
                    new ChangePasswordRequest(RIGHT_PASSWORD, refused)))
                    .isInstanceOfSatisfying(InvalidFieldException.class,
                            e -> assertThat(e.getField()).isEqualTo("newPassword"));
        }
        verifyNoInteractions(sessions, auditService);
    }

    // ---------- helpers ----------

    private static RegisterRequest register(String firstName, String lastName, String email, Role role,
            LocalDate dateOfBirth) {
        return new RegisterRequest(firstName, lastName, dateOfBirth, Gender.MALE, role, email, "Secret123");
    }

    private User clinician(boolean active, Instant lastLoginAt) {
        User user = new User("Dr", "Test", LocalDate.of(1980, 1, 1), Gender.FEMALE, Role.CLINICIAN, "dr@example.com",
                passwordEncoder.encode(RIGHT_PASSWORD));
        withId(user, 43L);
        ReflectionTestUtils.setField(user, "active", active);
        ReflectionTestUtils.setField(user, "lastLoginAt", lastLoginAt);
        return user;
    }

    private User patient(boolean active) {
        User user = new User("Demo Patient", "01", LocalDate.of(1992, 7, 1), Gender.MALE, Role.PATIENT, PATIENT_EMAIL, passwordEncoder.encode(RIGHT_PASSWORD));
        withId(user, 5L);
        ReflectionTestUtils.setField(user, "active", active);
        return user;
    }

    // In production the id comes from the database; here we set it the same way Hibernate would.
    private static User withId(User user, Long id) {
        ReflectionTestUtils.setField(user, "id", id);
        return user;
    }

    // ---------- refresh and logout ----------

    @Test
    void refreshWithAnOpenSessionGivesNewTokensForTheSameSession() {
        User patient = patient(true);
        AuthSession session = new AuthSession(SESSION_ID, 5L, "hash", NOW, NOW.plus(Duration.ofDays(30)));
        when(sessions.find("refresh-1")).thenReturn(new AuthSessionService.Lookup.Open(session));
        when(userRepository.findById(5L)).thenReturn(Optional.of(patient));
        when(sessions.rotate(session)).thenReturn(new AuthSessionService.Issued(SESSION_ID, "refresh-2"));
        when(jwtService.generateToken(patient, SESSION_ID)).thenReturn("access-2");

        AuthResponse response = authService.refresh(new RefreshRequest("refresh-1"));

        assertThat(response.accessToken()).isEqualTo("access-2");
        assertThat(response.refreshToken()).isEqualTo("refresh-2");
        verifyNoInteractions(auditService); // a normal refresh is not audited (it happens every few minutes)
    }

    @Test
    void refreshForADisabledAccountClosesTheSession() {
        AuthSession session = new AuthSession(SESSION_ID, 5L, "hash", NOW, NOW.plus(Duration.ofDays(30)));
        when(sessions.find("refresh-1")).thenReturn(new AuthSessionService.Lookup.Open(session));
        when(userRepository.findById(5L)).thenReturn(Optional.of(patient(false)));

        assertThatThrownBy(() -> authService.refresh(new RefreshRequest("refresh-1")))
                .isInstanceOf(InvalidRefreshTokenException.class);
        verify(sessions).revoke(session, AuthSession.RevokeReason.ACCOUNT_DISABLED);
        verify(sessions, never()).rotate(any());
        verifyNoInteractions(jwtService);
    }

    @Test
    void reusedRefreshTokenIsRefusedAndAudited() {
        AuthSession session = new AuthSession(SESSION_ID, 5L, "hash", NOW, NOW.plus(Duration.ofDays(30)));
        when(sessions.find("old-refresh")).thenReturn(new AuthSessionService.Lookup.Reused(session));

        assertThatThrownBy(() -> authService.refresh(new RefreshRequest("old-refresh")))
                .isInstanceOf(InvalidRefreshTokenException.class)
                .hasMessage("The refresh token is invalid or has expired; log in again");
        verify(auditService).refreshTokenReused(5L, SESSION_ID);
        verifyNoInteractions(jwtService);
    }

    @Test
    void unknownRefreshTokenIsRefused() {
        when(sessions.find("nope")).thenReturn(new AuthSessionService.Lookup.Invalid());

        assertThatThrownBy(() -> authService.refresh(new RefreshRequest("nope")))
                .isInstanceOf(InvalidRefreshTokenException.class);
        verifyNoInteractions(jwtService, auditService);
    }

    @Test
    void logoutClosesTheSessionOnceAndAuditsIt() {
        when(sessions.logout(5L, SESSION_ID)).thenReturn(true).thenReturn(false);

        authService.logout(5L, SESSION_ID);
        authService.logout(5L, SESSION_ID); // already closed: nothing more is written

        verify(auditService, times(1)).loggedOut(5L, SESSION_ID);
    }
}
