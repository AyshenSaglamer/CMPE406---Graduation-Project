package com.diamate.backend.service;

import java.time.Clock;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Function;
import java.util.stream.Collectors;

import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.ai.ServiceProbe;
import com.diamate.backend.api.dto.response.SystemStatusResponse;
import com.diamate.backend.api.dto.response.SystemStatusResponse.FoodCounts;
import com.diamate.backend.api.dto.response.SystemStatusResponse.RoleCount;
import com.diamate.backend.api.dto.response.SystemStatusResponse.ServiceStatus;
import com.diamate.backend.api.dto.response.SystemStatusResponse.UserCounts;
import com.diamate.backend.entity.Role;
import com.diamate.backend.repository.FoodCatalogRepository;
import com.diamate.backend.repository.UserRepository;

/**
 * The admin panel's System page (GET /admin/system, ADMIN only). The two Python services are asked at the same time
 * while the counts are read, so the answer takes at most about one probe timeout (ServiceProbe) even if both are down.
 */
@Service
public class SystemStatusService {

    private final UserRepository users;
    private final FoodCatalogRepository foods;
    private final ServiceProbe aiProbe;
    private final ServiceProbe foodVisionProbe;
    private final Clock clock;

    public SystemStatusService(UserRepository users, FoodCatalogRepository foods,
            @Qualifier("aiHealthProbe") ServiceProbe aiProbe,
            @Qualifier("foodVisionHealthProbe") ServiceProbe foodVisionProbe, Clock clock) {
        this.users = users;
        this.foods = foods;
        this.aiProbe = aiProbe;
        this.foodVisionProbe = foodVisionProbe;
        this.clock = clock;
    }

    @Transactional(readOnly = true)
    public SystemStatusResponse status() {
        try (ExecutorService probes = Executors.newVirtualThreadPerTaskExecutor()) {
            CompletableFuture<ServiceStatus> ai = CompletableFuture.supplyAsync(aiProbe::check, probes);
            CompletableFuture<ServiceStatus> foodVision = CompletableFuture.supplyAsync(foodVisionProbe::check, probes);

            UserCounts userCounts = userCounts(users.countByRole());
            FoodCounts foodCounts = new FoodCounts(foods.count(), foods.countByVerifiedTrue());

            List<ServiceStatus> services = new ArrayList<>();
            services.add(ServiceStatus.up("backend", null)); // it is answering this request
            services.add(ServiceStatus.up("database", null)); // the counts above were just read from it
            services.add(ai.join());
            services.add(foodVision.join());
            return new SystemStatusResponse(clock.instant(), userCounts, foodCounts, List.copyOf(services));
        }
    }

    /** Every role in enum order, 0 for a role without accounts. */
    private static UserCounts userCounts(List<RoleCount> rows) {
        Map<Role, RoleCount> byRole = rows.stream().collect(Collectors.toMap(RoleCount::role, Function.identity()));
        List<RoleCount> all = Arrays.stream(Role.values())
                .map(role -> byRole.getOrDefault(role, new RoleCount(role, 0, 0))).toList();
        return new UserCounts(all.stream().mapToLong(RoleCount::total).sum(),
                all.stream().mapToLong(RoleCount::active).sum(), all);
    }
}
