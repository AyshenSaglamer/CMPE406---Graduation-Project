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
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.servlet.support.ServletUriComponentsBuilder;

import com.diamate.backend.api.dto.request.FoodCreateRequest;
import com.diamate.backend.api.dto.request.FoodUpdateRequest;
import com.diamate.backend.api.dto.request.FoodVerificationRequest;
import com.diamate.backend.api.dto.response.AdminFoodResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.security.CurrentUser;
import com.diamate.backend.service.FoodCatalogService;

import jakarta.validation.Valid;

/** The food catalog for the admin web panel. Rules in FoodCatalogService. */
@RestController
@RequestMapping("/api/v1/admin/foods")
@PreAuthorize("hasRole('ADMIN')") // every endpoint in this controller: ADMIN only, others get 403
public class AdminFoodController {

    private final FoodCatalogService foods;

    public AdminFoodController(FoodCatalogService foods) {
        this.foods = foods;
    }

    /** q (text in the machine or display name, case ignored) and verified are optional; size 1-200. */
    @GetMapping
    public PageResponse<AdminFoodResponse> list(@RequestParam(required = false) String q,
            @RequestParam(required = false) Boolean verified, @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "50") int size) {
        return foods.search(q, verified, page, size);
    }

    /** 201 with the new food (unverified); 409 if the machine name is taken. */
    @PostMapping
    public ResponseEntity<AdminFoodResponse> create(@AuthenticationPrincipal Jwt jwt,
            @Valid @RequestBody FoodCreateRequest request) {
        AdminFoodResponse created = foods.create(CurrentUser.id(jwt), request);
        URI location = ServletUriComponentsBuilder.fromCurrentRequest().path("/{id}")
                .buildAndExpand(created.id()).toUri();
        return ResponseEntity.created(location).body(created);
    }

    /** Send every editable field. A change of calories, carbs or serving clears verified. */
    @PutMapping("/{foodId}")
    public AdminFoodResponse update(@AuthenticationPrincipal Jwt jwt, @PathVariable long foodId,
            @Valid @RequestBody FoodUpdateRequest request) {
        return foods.update(CurrentUser.id(jwt), foodId, request);
    }

    /** {"verified": true} marks the values checked; 409 for a food without calories or carbs. */
    @PatchMapping("/{foodId}/verification")
    public AdminFoodResponse verification(@AuthenticationPrincipal Jwt jwt, @PathVariable long foodId,
            @Valid @RequestBody FoodVerificationRequest request) {
        return foods.setVerified(CurrentUser.id(jwt), foodId, request.verified());
    }
}
