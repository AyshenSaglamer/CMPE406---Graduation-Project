package com.diamate.backend.api.dto.response;

import java.time.Instant;
import java.util.List;

import com.diamate.backend.entity.Role;

/**
 * GET /admin/system: account counts, the food catalog and whether each part of the system answers. No personal or
 * health data.
 */
public record SystemStatusResponse(Instant checkedAt, UserCounts users, FoodCounts foods,
        List<ServiceStatus> services) {

    /** All accounts (a caregiver's family members without a login count as patients). byRole: every role, enum order. */
    public record UserCounts(long total, long active, List<RoleCount> byRole) {
    }

    public record RoleCount(Role role, long total, long active) {
    }

    public record FoodCounts(long total, long verified) {
    }

    /** status UP or DOWN; responseTimeMs only for a service that was called and answered. */
    public record ServiceStatus(String name, String status, Long responseTimeMs) {

        public static ServiceStatus up(String name, Long responseTimeMs) {
            return new ServiceStatus(name, "UP", responseTimeMs);
        }

        public static ServiceStatus down(String name) {
            return new ServiceStatus(name, "DOWN", null);
        }
    }
}
