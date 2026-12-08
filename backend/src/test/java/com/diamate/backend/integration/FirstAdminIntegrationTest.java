package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;

import com.diamate.backend.api.dto.request.LoginRequest;
import com.diamate.backend.service.FirstAdminProperties;
import com.diamate.backend.service.FirstAdminSeeder;

/** The startup seed with the real database. */
class FirstAdminIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private NamedParameterJdbcTemplate jdbc;

    @Test
    void theSeededAdminCanLogInAndIsAudited() {
        String adminEmail = email("Seedadmin");

        long id = authService.createFirstAdmin("DiaMate", "Admin", adminEmail, PASSWORD);

        assertThat(authService.login(new LoginRequest(adminEmail, PASSWORD)).user().role().name()).isEqualTo("ADMIN");
        assertThat(jdbc.queryForObject("SELECT count(*) FROM audit_logs WHERE action = 'ADMIN_SEEDED' AND user_id = :id",
                Map.of("id", id), Long.class)).isEqualTo(1);
    }

    @Test
    void withAnAdminInTheDatabaseTheSeedChangesNothing() {
        admin(); // there is at least one ADMIN now
        String unusedEmail = email("Notcreated");
        long adminsBefore = admins();

        new FirstAdminSeeder(new FirstAdminProperties(unusedEmail, PASSWORD, "DiaMate", "Admin"), userRepository,
                authService).run(null);

        assertThat(admins()).isEqualTo(adminsBefore);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM users WHERE email = :e", Map.of("e", unusedEmail),
                Long.class)).isZero();
    }

    private long admins() {
        return jdbc.queryForObject("SELECT count(*) FROM users WHERE role = 'ADMIN'", Map.of(), Long.class);
    }
}
