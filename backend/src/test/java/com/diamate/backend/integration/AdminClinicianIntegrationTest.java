package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.LocalDate;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;

import com.diamate.backend.api.dto.request.CreateClinicianRequest;
import com.diamate.backend.api.dto.request.LoginRequest;
import com.diamate.backend.api.dto.request.RegisterRequest;
import com.diamate.backend.entity.Gender;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.EmailAlreadyRegisteredException;
import com.diamate.backend.exception.RegistrationNotAllowedException;

/** Doctors' accounts with the real database: no self sign-up, an admin opens them (POST /admin/clinicians). */
class AdminClinicianIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private NamedParameterJdbcTemplate jdbc;

    @Test
    void aClinicianCannotSignUpAndNothingIsWritten() {
        String doctorEmail = email("Selfdoc");

        assertThatThrownBy(() -> authService.register(new RegisterRequest("Self", "Doc", LocalDate.of(1980, 1, 1),
                Gender.OTHER, Role.CLINICIAN, doctorEmail, PASSWORD)))
                .isInstanceOf(RegistrationNotAllowedException.class);

        assertThat(jdbc.queryForObject("SELECT count(*) FROM users WHERE email = :e", Map.of("e", doctorEmail),
                Long.class)).isZero();
    }

    @Test
    void anAdminOpensADoctorWhoCanLogInWithTheTemporaryPassword() {
        long admin = admin();
        String doctorEmail = email("Newdoc");

        long doctor = authService.createClinician(admin,
                new CreateClinicianRequest("Ayşe", "Demir", doctorEmail.toUpperCase(), PASSWORD)).id();

        Map<String, Object> row = jdbc.queryForMap("""
                SELECT u.role, u.is_active, u.email, u.date_of_birth, u.gender,
                       (SELECT count(*) FROM clinician_profiles c WHERE c.user_id = u.id) AS profiles
                FROM users u WHERE u.id = :id""", Map.of("id", doctor));
        assertThat(row.get("role")).isEqualTo("CLINICIAN");
        assertThat(row.get("is_active")).isEqualTo(true);
        assertThat(row.get("email")).isEqualTo(doctorEmail); // stored lower case
        assertThat(row.get("date_of_birth")).isNull();
        assertThat(row.get("gender")).isNull();
        assertThat(((Number) row.get("profiles")).longValue()).isEqualTo(1);

        // One audit row: the admin did it, the new account is the entity, and no email or password is in it.
        Map<String, Object> audit = jdbc.queryForMap("""
                SELECT user_id, entity_type, entity_id, success, details::text AS details FROM audit_logs
                WHERE action = 'CLINICIAN_CREATED' AND entity_id = :id""", Map.of("id", String.valueOf(doctor)));
        assertThat(((Number) audit.get("user_id")).longValue()).isEqualTo(admin);
        assertThat(audit.get("entity_type")).isEqualTo("USER");
        assertThat(audit.get("success")).isEqualTo(true);
        assertThat(audit.get("details")).isNull();

        assertThat(authService.login(new LoginRequest(doctorEmail, PASSWORD)).accessToken()).isNotBlank();
    }

    @Test
    void aTakenEmailIsRefused() {
        String takenEmail = email("Taken");
        registerWithEmail("Taken", Role.CAREGIVER, takenEmail);

        assertThatThrownBy(() -> authService.createClinician(admin(),
                new CreateClinicianRequest("Dr", "Test", takenEmail, PASSWORD)))
                .isInstanceOf(EmailAlreadyRegisteredException.class);
    }
}
