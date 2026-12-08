package com.diamate.backend.api.controller;

import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.diamate.backend.api.dto.request.TreatmentPlanRequest;
import com.diamate.backend.api.dto.response.TreatmentPlanResponse;
import com.diamate.backend.security.CurrentUser;
import com.diamate.backend.service.TreatmentPlanService;

import jakarta.validation.Valid;

/**
 * The active treatment plan of a patient. Reading: the patient, or a clinician / caregiver whose ACTIVE relationship
 * allows reports (404 otherwise). Writing (PUT): clinicians only, with clinical_write (404 otherwise).
 */
@RestController
@RequestMapping("/api/v1/patients/{patientId}/treatment-plan")
public class TreatmentPlanController {

    private final TreatmentPlanService service;

    public TreatmentPlanController(TreatmentPlanService service) {
        this.service = service;
    }

    /** 404 "No active plan" when there is none. */
    @GetMapping
    public TreatmentPlanResponse get(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId) {
        return service.getActive(CurrentUser.id(jwt), patientId);
    }

    /** Closes the active plans and opens a new one starting today; returns the new plan (200). */
    @PutMapping
    @PreAuthorize("hasRole('CLINICIAN')")
    public TreatmentPlanResponse replace(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @Valid @RequestBody TreatmentPlanRequest request) {
        return service.replace(CurrentUser.id(jwt), patientId, request);
    }
}
