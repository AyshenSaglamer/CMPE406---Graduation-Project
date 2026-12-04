package com.diamate.backend.service;

import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.RecommendationResponse;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.PatientAccessRepository;
import com.diamate.backend.repository.RecommendationRepository;

/**
 * A doctor's notes and recommendations to a patient (the recommendations table, UC-15).
 *
 * Every doctor on the patient's care team (an ACTIVE relationship) may write and read them; no data permission is
 * needed, because a note is the doctor's message to the patient, not the patient's data, and the patient chose the
 * doctor by inviting them. (The care_relationships.can_add_recommendations flag is therefore not used.)
 * - writing: a CLINICIAN (role checked in the controller) on the patient's care team;
 * - reading: the patient, or a doctor on their care team (audited like other reads of the patient's file);
 * - marking as read: the patient only.
 * A caregiver, a former doctor and anyone else get 404, like the other patient endpoints.
 */
@Service
public class RecommendationService {

    private static final String NOT_FOUND = "Recommendation not found";
    private static final String PATIENT_NOT_FOUND = "Patient not found";

    private final RecommendationRepository repository;
    private final PatientAccessRepository patientAccessRepository;
    private final HealthDataAccess access;

    public RecommendationService(RecommendationRepository repository, PatientAccessRepository patientAccessRepository,
            HealthDataAccess access) {
        this.repository = repository;
        this.patientAccessRepository = patientAccessRepository;
        this.access = access;
    }

    /** Newest first. Not @Transactional: a doctor's read writes an audit row in its own transaction. */
    public PageResponse<RecommendationResponse> list(long viewerId, long patientId, int page, int size) {
        Pageable pageable = LogRules.page(page, size);
        if (viewerId != patientId) {
            requireCareTeamDoctor(viewerId, patientId);
            access.recordAllowedRead(viewerId, patientId, PatientDataType.RECOMMENDATIONS);
        }
        long total = repository.count(patientId);
        var items = repository.findPage(patientId, pageable.getPageSize(), pageable.getOffset()).stream()
                .map(RecommendationResponse::from)
                .toList();
        int totalPages = (int) ((total + size - 1) / size);
        return new PageResponse<>(items, page, size, total, totalPages);
    }

    /**
     * The doctor writes a note to the patient. The note itself records who wrote it and when (like a health log's
     * entered_by), so no separate audit row.
     */
    @Transactional
    public RecommendationResponse create(long clinicianId, long patientId, String message) {
        if (clinicianId == patientId) {
            throw new ResourceNotFoundException(PATIENT_NOT_FOUND);
        }
        requireCareTeamDoctor(clinicianId, patientId);
        long id = repository.insert(patientId, clinicianId, message.strip());
        return repository.find(patientId, id).map(RecommendationResponse::from).orElseThrow();
    }

    /** The patient opened the note. Only the patient themself; anyone else gets 404. */
    @Transactional
    public RecommendationResponse markRead(long viewerId, long patientId, long recommendationId) {
        if (viewerId != patientId) {
            throw new ResourceNotFoundException(NOT_FOUND);
        }
        repository.find(patientId, recommendationId).orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
        repository.markRead(patientId, recommendationId);
        return repository.find(patientId, recommendationId).map(RecommendationResponse::from).orElseThrow();
    }

    private void requireCareTeamDoctor(long clinicianId, long patientId) {
        if (!patientAccessRepository.isCareTeamClinician(clinicianId, patientId)) {
            throw new ResourceNotFoundException(PATIENT_NOT_FOUND);
        }
    }
}
