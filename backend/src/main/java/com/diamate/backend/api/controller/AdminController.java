package com.diamate.backend.api.controller;

import java.net.URI;

import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.servlet.support.ServletUriComponentsBuilder;

import com.diamate.backend.api.dto.request.AccountStatusRequest;
import com.diamate.backend.api.dto.request.CreateClinicianRequest;
import com.diamate.backend.api.dto.response.AdminUserResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.Role;
import com.diamate.backend.security.CurrentUser;
import com.diamate.backend.service.AuthService;
import com.diamate.backend.service.UserService;

import jakarta.validation.Valid;

@RestController
@RequestMapping("/api/v1/admin")
@PreAuthorize("hasRole('ADMIN')") // every endpoint in this controller: ADMIN only, others get 403
public class AdminController {

    private final UserService userService;
    private final AuthService authService;

    public AdminController(UserService userService, AuthService authService) {
        this.userService = userService;
        this.authService = authService;
    }

    /**
     * Opens a doctor's account (doctors cannot sign up themselves). 201 with the new account and a Location to it in
     * /admin/users; 409 if the email is taken; 400 for a bad field or a password the policy refuses.
     */
    @PostMapping("/clinicians")
    public ResponseEntity<AdminUserResponse> createClinician(@AuthenticationPrincipal Jwt jwt,
            @Valid @RequestBody CreateClinicianRequest request) {
        AdminUserResponse created = authService.createClinician(CurrentUser.id(jwt), request);
        URI location = ServletUriComponentsBuilder.fromCurrentContextPath().path("/api/v1/admin/users/{id}")
                .buildAndExpand(created.id()).toUri();
        return ResponseEntity.created(location).body(created);
    }

    /**
     * Account list with optional filters: q (text in the name or email, case ignored), role, active; page / size as
     * in the other lists (size 1-200). Oldest account first.
     */
    @GetMapping("/users")
    public PageResponse<AdminUserResponse> users(@RequestParam(required = false) String q,
            @RequestParam(required = false) Role role, @RequestParam(required = false) Boolean active,
            @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "50") int size) {
        return userService.searchUsers(q, role, active, page, size);
    }

    /**
     * {"active": false} stops an account at once: no login (403) and every token it already has gets 401.
     * {"active": true} turns it on again.
     */
    @PatchMapping("/users/{userId}/status")
    public AdminUserResponse changeStatus(@AuthenticationPrincipal Jwt jwt, @PathVariable long userId,
            @Valid @RequestBody AccountStatusRequest request) {
        return userService.changeStatus(CurrentUser.id(jwt), userId, request.active());
    }
    
}