package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.groups.Tuple.tuple;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import com.diamate.backend.ai.ServiceProbe;
import com.diamate.backend.api.dto.response.SystemStatusResponse;
import com.diamate.backend.api.dto.response.SystemStatusResponse.RoleCount;
import com.diamate.backend.api.dto.response.SystemStatusResponse.ServiceStatus;
import com.diamate.backend.entity.Role;
import com.diamate.backend.repository.FoodCatalogRepository;
import com.diamate.backend.repository.UserRepository;

@ExtendWith(MockitoExtension.class)
class SystemStatusServiceTest {

    private static final Instant NOW = Instant.parse("2026-12-06T12:00:00Z");

    @Mock
    private UserRepository users;

    @Mock
    private FoodCatalogRepository foods;

    @Mock
    private ServiceProbe aiProbe;

    @Mock
    private ServiceProbe foodVisionProbe;

    private SystemStatusService service;

    @BeforeEach
    void setUp() {
        service = new SystemStatusService(users, foods, aiProbe, foodVisionProbe, Clock.fixed(NOW, ZoneOffset.UTC));
    }

    @Test
    void everyRoleIsListedEvenWithoutAccountsAndServicesAreChecked() {
        when(users.countByRole()).thenReturn(List.of(
                new RoleCount(Role.PATIENT, 40, 38),
                new RoleCount(Role.CLINICIAN, 3, 3)));
        when(foods.count()).thenReturn(125L);
        when(foods.countByVerifiedTrue()).thenReturn(7L);
        when(aiProbe.check()).thenReturn(new ServiceStatus("ai-service", "UP", 12L));
        when(foodVisionProbe.check()).thenReturn(new ServiceStatus("food-vision", "DOWN", null));

        SystemStatusResponse status = service.status();

        assertThat(status.checkedAt()).isEqualTo(NOW);
        assertThat(status.users().total()).isEqualTo(43);
        assertThat(status.users().active()).isEqualTo(41);
        // In the order of the Role enum, with 0 for a role nobody has.
        assertThat(status.users().byRole()).containsExactly(
                new RoleCount(Role.PATIENT, 40, 38),
                new RoleCount(Role.CLINICIAN, 3, 3),
                new RoleCount(Role.CAREGIVER, 0, 0),
                new RoleCount(Role.ADMIN, 0, 0));
        assertThat(status.foods().total()).isEqualTo(125);
        assertThat(status.foods().verified()).isEqualTo(7);
        // The backend answers this request and read the database for it, so both are up.
        assertThat(status.services()).extracting(ServiceStatus::name, ServiceStatus::status).containsExactly(
                tuple("backend", "UP"),
                tuple("database", "UP"),
                tuple("ai-service", "UP"),
                tuple("food-vision", "DOWN"));
    }
}
