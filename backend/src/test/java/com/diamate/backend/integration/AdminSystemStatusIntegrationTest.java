package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.groups.Tuple.tuple;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import com.diamate.backend.api.dto.response.SystemStatusResponse;
import com.diamate.backend.api.dto.response.SystemStatusResponse.RoleCount;
import com.diamate.backend.api.dto.response.SystemStatusResponse.ServiceStatus;
import com.diamate.backend.entity.Role;
import com.diamate.backend.service.SystemStatusService;
import com.diamate.backend.service.UserService;

/** GET /admin/system with the real database; the AI services are not running in the tests, so they are DOWN. */
class AdminSystemStatusIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private SystemStatusService system;

    @Autowired
    private UserService users;

    @Test
    void countsFollowTheAccountsAndTheirStatus() {
        SystemStatusResponse before = system.status();
        long admin = admin();
        long doctor = register("Countdoc", Role.CLINICIAN);
        register("Countpat", Role.PATIENT);
        users.changeStatus(admin, doctor, false);

        SystemStatusResponse after = system.status();

        assertThat(clinicians(after).total()).isEqualTo(clinicians(before).total() + 1);
        assertThat(clinicians(after).active()).isEqualTo(clinicians(before).active()); // the new one is stopped
        // admin, doctor, patient, and the admin that register(CLINICIAN) makes to open the doctor
        assertThat(after.users().total()).isEqualTo(before.users().total() + 4);
        assertThat(after.users().byRole()).extracting(RoleCount::role).containsExactly(Role.values());
        // Food-101 rows (V10) and the Turkish dishes (V9) are in every database.
        assertThat(after.foods().total()).isGreaterThanOrEqualTo(125);
        assertThat(after.services()).extracting(ServiceStatus::name, ServiceStatus::status)
                .contains(tuple("database", "UP"),
                        tuple("ai-service", "DOWN"));
    }

    private static RoleCount clinicians(SystemStatusResponse status) {
        return status.users().byRole().stream().filter(r -> r.role() == Role.CLINICIAN).findFirst().orElseThrow();
    }
}
