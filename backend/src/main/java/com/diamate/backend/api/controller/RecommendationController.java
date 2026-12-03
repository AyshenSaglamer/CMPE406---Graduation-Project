package com.diamate.backend.api.controller;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.diamate.backend.api.dto.request.RecommendationRequest;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.RecommendationResponse;
import com.diamate.backend.security.CurrentUser;
import com.diamate.backend.service.RecommendationService;

import jakarta.validation.Valid;

/**
 * A doctor's notes and recommendations to a patient (web panel: write; mobile app: read). Who may do what for THIS
 * patient depends on the care relationship's "recommend" permission, which RecommendationService checks (404
 * otherwise).
 */
@RestController
@RequestMapping("/api/v1/patients/{patientId}/recommendations")
public class RecommendationController {

    private final RecommendationService service;

    public RecommendationController(RecommendationService service) {
        this.service = service;
    }

    /** Newest first. The patient, or a care team member with the "recommend" permission. */
    @GetMapping
    public PageResponse<RecommendationResponse> list(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "50") int size) {
        return service.list(CurrentUser.id(jwt), patientId, page, size);
    }

    /** Body: {"message":"..."} (at most 2000 characters). 201 with the note. */
    @PostMapping
    @PreAuthorize("hasRole('CLINICIAN')")
    public ResponseEntity<RecommendationResponse> create(@AuthenticationPrincipal Jwt jwt,
            @PathVariable long patientId, @Valid @RequestBody RecommendationRequest request) {
        // No Location header: a single note has no endpoint of its own; the list has it.
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(service.create(CurrentUser.id(jwt), patientId, request.message()));
    }

    /** The patient opened the note: sets readAt (the first time only). No body. */
    @PostMapping("/{recommendationId}/read")
    @PreAuthorize("hasRole('PATIENT')")
    public RecommendationResponse markRead(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long recommendationId) {
        return service.markRead(CurrentUser.id(jwt), patientId, recommendationId);
    }
}
