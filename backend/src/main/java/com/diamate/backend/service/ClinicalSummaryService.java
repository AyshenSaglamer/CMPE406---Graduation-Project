package com.diamate.backend.service;

import java.util.List;

import org.springframework.stereotype.Service;

import com.diamate.backend.api.dto.response.ClinicalSummaryResponse;
import com.diamate.backend.api.dto.response.GlucoseMetricsResponse;
import com.diamate.backend.api.dto.response.LatestLabResponse;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.ClinicalSummaryRepository;

/**
 * Read-only clinical summaries from the database views. The viewer needs read access to the clinical data (shared
 * with can_view_reports); no access is a 404. The glucose metrics are computed from glucose readings, so they also
 * need the glucose permission. Not @Transactional: the access check may write an audit row in its own
 * transaction (see HealthDataAccess).
 */
@Service
public class ClinicalSummaryService {

    private final ClinicalSummaryRepository repository;
    private final HealthDataAccess access;

    public ClinicalSummaryService(ClinicalSummaryRepository repository, HealthDataAccess access) {
        this.repository = repository;
        this.access = access;
    }

    /** Without readings in the last 14 days: readings = 0, daysWithData = 0, everything else null. */
    public GlucoseMetricsResponse glucoseMetrics(long viewerId, long patientId) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        // The readings themselves are glucose data: also needs the glucose permission (same rule as AiService).
        access.checkCanRead(viewerId, patientId, PatientDataType.GLUCOSE_LOGS);
        return repository.findGlucoseMetrics(patientId).orElseGet(GlucoseMetricsResponse::empty);
    }

    public List<LatestLabResponse> latestLabs(long viewerId, long patientId) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return repository.findLatestLabs(patientId);
    }

    public ClinicalSummaryResponse clinicalSummary(long viewerId, long patientId) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return repository.findSummary(patientId)
                .orElseThrow(() -> new ResourceNotFoundException("Patient not found"));
    }
}
