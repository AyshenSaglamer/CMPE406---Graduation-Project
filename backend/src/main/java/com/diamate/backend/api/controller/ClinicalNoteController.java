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

import com.diamate.backend.api.dto.request.ClinicalNoteRequest;
import com.diamate.backend.api.dto.response.ClinicalNoteResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.security.CurrentUser;
import com.diamate.backend.service.ClinicalNoteService;

import jakarta.validation.Valid;

/**
 * Visit notes of a patient. Reading: the patient, or a clinician / caregiver whose ACTIVE relationship allows reports
 * (404 otherwise). Writing (POST, PUT): clinicians only, with clinical_write (404 otherwise), and only the clinician who
 * wrote a note may change it (403 otherwise). DELETE is open to the patient too, who may delete a note whose clinician
 * no longer has clinical_write (403 otherwise); the service decides.
 */
@RestController
@RequestMapping("/api/v1/patients/{patientId}/clinical-notes")
public class ClinicalNoteController {

    private final ClinicalNoteService service;

    public ClinicalNoteController(ClinicalNoteService service) {
        this.service = service;
    }

    /** Always 201 + Location: notes have no clientUuid. */
    @PostMapping
    @PreAuthorize("hasRole('CLINICIAN')")
    public ResponseEntity<ClinicalNoteResponse> create(@AuthenticationPrincipal Jwt jwt,
            @PathVariable long patientId, @Valid @RequestBody ClinicalNoteRequest request) {
        ClinicalNoteResponse created = service.create(CurrentUser.id(jwt), patientId, request);
        URI location = ServletUriComponentsBuilder.fromCurrentRequest().path("/{id}").buildAndExpand(created.id())
                .toUri();
        return ResponseEntity.created(location).body(created);
    }

    /**
     * Newest first (by visitDate). Without from/to: the last 365 days. from/to are instants; the list covers the UTC
     * dates they span.
     */
    @GetMapping
    public PageResponse<ClinicalNoteResponse> list(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @RequestParam(required = false) Instant from, @RequestParam(required = false) Instant to,
            @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "50") int size) {
        return service.list(CurrentUser.id(jwt), patientId, from, to, page, size);
    }

    @GetMapping("/{id}")
    public ClinicalNoteResponse get(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long id) {
        return service.get(CurrentUser.id(jwt), patientId, id);
    }

    /** Replaces all editable fields. Only the clinician who wrote the note. */
    @PutMapping("/{id}")
    @PreAuthorize("hasRole('CLINICIAN')")
    public ClinicalNoteResponse update(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long id, @Valid @RequestBody ClinicalNoteRequest request) {
        return service.update(CurrentUser.id(jwt), patientId, id, request);
    }

    /** Soft delete: 204. The author, or the patient when the author lost clinical_write (or has no account). */
    @DeleteMapping("/{id}")
    @PreAuthorize("hasAnyRole('CLINICIAN', 'PATIENT')")
    public ResponseEntity<Void> delete(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long id) {
        service.delete(CurrentUser.id(jwt), patientId, id);
        return ResponseEntity.noContent().build();
    }
}
