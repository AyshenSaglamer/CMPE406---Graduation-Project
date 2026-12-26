package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.after;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.timeout;
import static org.mockito.Mockito.verify;

import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;

import com.diamate.backend.api.dto.request.LoginRequest;
import com.diamate.backend.api.dto.request.RefreshRequest;
import com.diamate.backend.api.dto.request.ResetPasswordRequest;
import com.diamate.backend.api.dto.response.AuthResponse;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.AccountLockedException;
import com.diamate.backend.exception.InvalidCredentialsException;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.InvalidRefreshTokenException;
import com.diamate.backend.service.PasswordResetService;

/** "Forgot password?" against the real password_reset_codes table (V20). Only the mail server is replaced. */
@TestPropertySource(properties = "spring.mail.host=mail.invalid")
class PasswordResetIntegrationTest extends PostgresIntegrationTest {

    private static final String NEW_PASSWORD = "Integration-New-Pass-77";

    @Autowired
    private PasswordResetService passwordReset;

    @Autowired
    private JdbcTemplate jdbc;

    @MockitoBean
    private JavaMailSender mailSender;

    @Test
    void theEmailedCodeSetsANewPasswordOnceAndEndsEverySession() {
        String email = email("Forgot");
        long userId = registerWithEmail("Forgot", Role.PATIENT, email);
        AuthResponse phone = authService.login(new LoginRequest(email, PASSWORD));

        passwordReset.requestCode("  " + email.toUpperCase(Locale.ROOT) + " ");
        String code = emailedCode(email);
        assertThat(jdbc.queryForObject("select code_hash from password_reset_codes where user_id = ?", String.class,
                userId)).startsWith("$2").doesNotContain(code);

        passwordReset.reset(new ResetPasswordRequest(email, code, NEW_PASSWORD));

        assertThatThrownBy(() -> authService.login(new LoginRequest(email, PASSWORD)))
                .isInstanceOf(InvalidCredentialsException.class);
        assertThat(authService.login(new LoginRequest(email, NEW_PASSWORD))).isNotNull();
        assertThatThrownBy(() -> authService.refresh(new RefreshRequest(phone.refreshToken())))
                .isInstanceOf(InvalidRefreshTokenException.class);
        assertRefused(email, code); // used up
        assertThat(audited(userId, "PASSWORD_RESET_REQUESTED")).isEqualTo(1L);
        assertThat(audited(userId, "PASSWORD_RESET")).isEqualTo(1L);
    }

    @Test
    void aLockedAccountOpensAgain() {
        String email = email("Locked");
        registerWithEmail("Locked", Role.CAREGIVER, email);
        for (int i = 0; i < 5; i++) {
            assertThatThrownBy(() -> authService.login(new LoginRequest(email, "Wrong-Password-1")));
        }
        assertThatThrownBy(() -> authService.login(new LoginRequest(email, PASSWORD)))
                .isInstanceOf(AccountLockedException.class);

        passwordReset.requestCode(email);
        passwordReset.reset(new ResetPasswordRequest(email, emailedCode(email), NEW_PASSWORD));

        assertThat(authService.login(new LoginRequest(email, NEW_PASSWORD))).isNotNull();
    }

    @Test
    void fiveWrongCodesEndTheCode() {
        String email = email("Guess");
        registerWithEmail("Guess", Role.PATIENT, email);
        passwordReset.requestCode(email);
        String code = emailedCode(email);
        String wrong = code.equals("000000") ? "000001" : "000000";

        for (int i = 0; i < 5; i++) {
            assertRefused(email, wrong);
        }

        assertRefused(email, code); // the right one, too late
        assertThat(authService.login(new LoginRequest(email, PASSWORD))).isNotNull();
    }

    @Test
    void anExpiredCodeIsRefusedAndARefusedPasswordDoesNotUseTheCode() {
        String email = email("Expired");
        long userId = registerWithEmail("Expired", Role.PATIENT, email);
        passwordReset.requestCode(email);
        String code = emailedCode(email);

        assertThatThrownBy(() -> passwordReset.reset(new ResetPasswordRequest(email, code, email)))
                .isInstanceOf(InvalidFieldException.class);
        assertThat(jdbc.queryForObject("select failed_attempts from password_reset_codes where user_id = ?",
                Integer.class, userId)).isZero();

        jdbc.update("update password_reset_codes set expires_at = now() - interval '1 second' where user_id = ?", userId);
        assertRefused(email, code);
    }

    @Test
    void atMostOneCodeAMinuteAndFiveADay() {
        String email = email("Often");
        long userId = registerWithEmail("Often", Role.PATIENT, email);
        for (int i = 1; i <= 7; i++) {
            passwordReset.requestCode(email);
            passwordReset.requestCode(email); // within the same minute: ignored
            assertThat(jdbc.queryForObject("select codes_in_window from password_reset_codes where user_id = ?",
                    Integer.class, userId)).isEqualTo(Math.min(i, 5));
            jdbc.update("update password_reset_codes set sent_at = sent_at - interval '2 minutes' where user_id = ?", userId);
        }

        jdbc.update("update password_reset_codes set window_started_at = now() - interval '25 hours' where user_id = ?", userId);
        passwordReset.requestCode(email);
        assertThat(jdbc.queryForObject("select codes_in_window from password_reset_codes where user_id = ?",
                Integer.class, userId)).isEqualTo(1);
    }

    @Test
    void unknownDisabledAndDoctorAccountsGetNoCodeAndNoHint() {
        String doctor = email("Doctor");
        registerWithEmail("Doctor", Role.CLINICIAN, doctor);
        String disabled = email("Off");
        jdbc.update("update users set is_active = false where id = ?", registerWithEmail("Off", Role.PATIENT, disabled));

        for (String email : new String[] { email("nobody"), doctor, disabled }) {
            passwordReset.requestCode(email); // no error
            assertRefused(email, "123456");
        }
        verify(mailSender, after(500).never()).send(any(SimpleMailMessage.class));
        verify(mailSender, never()).send(any(SimpleMailMessage[].class));
    }

    private void assertRefused(String email, String code) {
        assertThatThrownBy(() -> passwordReset.reset(new ResetPasswordRequest(email, code, NEW_PASSWORD)))
                .isInstanceOf(InvalidFieldException.class).hasMessageContaining("wrong or has expired");
    }

    private String emailedCode(String email) {
        ArgumentCaptor<SimpleMailMessage> mail = ArgumentCaptor.forClass(SimpleMailMessage.class);
        verify(mailSender, timeout(5000)).send(mail.capture());
        assertThat(mail.getValue().getTo()).containsExactly(email);
        Matcher code = Pattern.compile("\\b\\d{6}\\b").matcher(mail.getValue().getText());
        assertThat(code.find()).isTrue();
        return code.group();
    }

    private Long audited(long userId, String action) {
        return jdbc.queryForObject("select count(*) from audit_logs where user_id = ? and action = ?", Long.class,
                userId, action);
    }
}
