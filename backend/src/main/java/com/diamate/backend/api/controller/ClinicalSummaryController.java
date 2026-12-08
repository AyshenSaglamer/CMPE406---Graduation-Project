package com.diamate.backend.api.controller;

import java.util.List;

import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.diamate.backend.api.dto.response.ClinicalSummaryResponse;
import com.diamate.backend.api.dto.response.GlucoseMetricsResponse;
import com.diamate.backend.api.dto.response.LatestLabResponse;
import com.diamate.backend.security.CurrentUser;
import com.diamate.backend.service.ClinicalSummaryService;

/**
 * Read-only summaries from the database views. Any authenticated role; the service lets through the patient, or a
 * clinician / caregiver whose ACTIVE relationship allows reports (404 otherwise).
 */
@RestController
@RequestMapping("/api/v1/patients/{patientId}")
public class ClinicalSummaryController {

    private final ClinicalSummaryService service;

    public ClinicalSummaryController(ClinicalSummaryService service) {
        this.service = service;
    }

    /** Last 14 days. No readings: 200 with readings = 0. */
    @GetMapping("/glucose-metrics")
    public GlucoseMetricsResponse glucoseMetrics(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId) {
        return service.glucoseMetrics(CurrentUser.id(jwt), patientId);
    }

    /** The newest result of each test type. */
    @GetMapping("/latest-labs")
    public List<LatestLabResponse> latestLabs(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId) {
        return service.latestLabs(CurrentUser.id(jwt), patientId);
    }

    @GetMapping("/clinical-summary")
    public ClinicalSummaryResponse clinicalSummary(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId) {
        return service.clinicalSummary(CurrentUser.id(jwt), patientId);
    }
}
