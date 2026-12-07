package com.diamate.backend.api.controller;

import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import com.diamate.backend.api.dto.response.SystemStatusResponse;
import com.diamate.backend.service.SystemStatusService;

/** The admin panel's System page: account and food counts, and whether each service answers. */
@RestController
@PreAuthorize("hasRole('ADMIN')") // ADMIN only, others get 403
public class AdminSystemController {

    private final SystemStatusService system;

    public AdminSystemController(SystemStatusService system) {
        this.system = system;
    }

    @GetMapping("/api/v1/admin/system")
    public SystemStatusResponse status() {
        return system.status();
    }
}
