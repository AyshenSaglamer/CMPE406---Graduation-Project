package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import com.diamate.backend.api.dto.response.AdminUserResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.Role;
import com.diamate.backend.service.UserService;

/** GET /admin/users filters with the real database: text in the name or email, role, status, paging. */
class AdminUserSearchIntegrationTest extends PostgresIntegrationTest {

    @Autowired
    private UserService users;

    @Test
    void searchMatchesNameOrEmailIgnoringCase() {
        // A word no other test uses, so the results are only this test's accounts.
        String tag = "zq" + UUID.randomUUID().toString().substring(0, 6);
        long byFirstName = register(tag + "Ayse", Role.PATIENT);
        long byEmail = registerWithEmail("Other", Role.CAREGIVER, "x." + tag + "@it.diamate.test");
        register("Unrelated", Role.PATIENT);

        PageResponse<AdminUserResponse> found = users.searchUsers(tag.toUpperCase(), null, null, 0, 50);

        assertThat(found.items()).extracting(AdminUserResponse::id).containsExactly(byFirstName, byEmail);
        assertThat(found.totalElements()).isEqualTo(2);
    }

    @Test
    void searchMatchesTheFullName() {
        String tag = "zq" + UUID.randomUUID().toString().substring(0, 6);
        long doctor = register(tag, Role.CLINICIAN); // last name "Test"

        assertThat(users.searchUsers(tag + " test", null, null, 0, 50).items())
                .extracting(AdminUserResponse::id).containsExactly(doctor);
    }

    @Test
    void roleAndStatusFiltersCombineWithTheText() {
        String tag = "zq" + UUID.randomUUID().toString().substring(0, 6);
        long admin = admin();
        long activeDoctor = register(tag + "A", Role.CLINICIAN);
        long stoppedDoctor = register(tag + "B", Role.CLINICIAN);
        long patient = register(tag + "C", Role.PATIENT);
        users.changeStatus(admin, stoppedDoctor, false);

        assertThat(users.searchUsers(tag, Role.CLINICIAN, null, 0, 50).items())
                .extracting(AdminUserResponse::id).containsExactly(activeDoctor, stoppedDoctor);
        assertThat(users.searchUsers(tag, Role.CLINICIAN, false, 0, 50).items())
                .extracting(AdminUserResponse::id).containsExactly(stoppedDoctor);
        assertThat(users.searchUsers(tag, null, true, 0, 50).items())
                .extracting(AdminUserResponse::id).containsExactly(activeDoctor, patient);
    }

    @Test
    void percentAndUnderscoreAreNotWildcards() {
        String tag = "zq" + UUID.randomUUID().toString().substring(0, 6);
        register(tag + "Plain", Role.PATIENT);

        // "_" would match any one character and "%" anything if they were not escaped.
        assertThat(users.searchUsers(tag + "_lain", null, null, 0, 50).items()).isEmpty();
        assertThat(users.searchUsers(tag + "%", null, null, 0, 50).items()).isEmpty();
    }

    @Test
    void pagesAreOrderedById() {
        String tag = "zq" + UUID.randomUUID().toString().substring(0, 6);
        long first = register(tag + "A", Role.PATIENT);
        long second = register(tag + "B", Role.PATIENT);
        long third = register(tag + "C", Role.PATIENT);

        PageResponse<AdminUserResponse> page0 = users.searchUsers(tag, null, null, 0, 2);
        PageResponse<AdminUserResponse> page1 = users.searchUsers(tag, null, null, 1, 2);

        assertThat(page0.items()).extracting(AdminUserResponse::id).containsExactly(first, second);
        assertThat(page1.items()).extracting(AdminUserResponse::id).containsExactly(third);
        assertThat(page0.totalElements()).isEqualTo(3);
        assertThat(page0.totalPages()).isEqualTo(2);
    }
}
