package com.diamate.backend.api.controller;

import java.net.URI;
import java.time.Instant;

import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.servlet.support.ServletUriComponentsBuilder;

import com.diamate.backend.api.dto.request.ClinicalEventRequest;
import com.diamate.backend.api.dto.response.ClinicalEventResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.security.CurrentUser;
import com.diamate.backend.service.CreateResult;
import com.diamate.backend.service.ClinicalEventService;

import jakarta.validation.Valid;

/**
 * Serious clinical events of a patient. Reading: the patient, or a clinician / caregiver whose ACTIVE relationship allows
 * reports (404 otherwise). Writing: the patient, or a clinician / caregiver with clinical_write (404 otherwise);
 * a record can only be changed by the person who entered it (403 otherwise). source is set by the server.
 */
@RestController
@RequestMapping("/api/v1/patients/{patientId}/clinical-events")
public class ClinicalEventController {

    private final ClinicalEventService service;

    public ClinicalEventController(ClinicalEventService service) {
        this.service = service;
    }

    /** 201 + Location for a new record; 200 with the existing one when the same clientUuid was already saved. */
    @PostMapping
    @PreAuthorize("hasAnyRole('PATIENT', 'CAREGIVER', 'CLINICIAN')")
    public ResponseEntity<ClinicalEventResponse> create(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @Valid @RequestBody ClinicalEventRequest request) {
        CreateResult<ClinicalEventResponse> result = service.create(CurrentUser.id(jwt), CurrentUser.role(jwt), patientId,
                request);
        if (!result.created()) {
            return ResponseEntity.ok(result.log());
        }
        URI location = ServletUriComponentsBuilder.fromCurrentRequest().path("/{id}")
                .buildAndExpand(result.log().id()).toUri();
        return ResponseEntity.created(location).body(result.log());
    }

    /** Newest first. Without from/to: the last 365 days. */
    @GetMapping
    public PageResponse<ClinicalEventResponse> list(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @RequestParam(required = false) Instant from,
            @RequestParam(required = false) Instant to, @RequestParam(defaultValue = "0") int page,
            @RequestParam(defaultValue = "50") int size) {
        return service.list(CurrentUser.id(jwt), patientId, from, to, page, size);
    }

    @GetMapping("/{id}")
    public ClinicalEventResponse get(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long id) {
        return service.get(CurrentUser.id(jwt), patientId, id);
    }

    /** Replaces all editable fields. Only the person who entered the record. */
    @PutMapping("/{id}")
    @PreAuthorize("hasAnyRole('PATIENT', 'CAREGIVER', 'CLINICIAN')")
    public ClinicalEventResponse update(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long id, @Valid @RequestBody ClinicalEventRequest request) {
        return service.update(CurrentUser.id(jwt), patientId, id, request);
    }

    /** Soft delete: 204, and the record no longer appears in any list. */
    @DeleteMapping("/{id}")
    @PreAuthorize("hasAnyRole('PATIENT', 'CAREGIVER', 'CLINICIAN')")
    public ResponseEntity<Void> delete(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long id) {
        service.delete(CurrentUser.id(jwt), patientId, id);
        return ResponseEntity.noContent().build();
    }
}
