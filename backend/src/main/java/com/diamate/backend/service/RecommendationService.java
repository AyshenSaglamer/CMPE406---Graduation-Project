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
 * A clinician's notes and recommendations to a patient (the recommendations table, UC-15). Shared with the
 * care relationship's "recommend" permission (can_add_recommendations), which the patient grants:
 * - writing: a CLINICIAN (role checked in the controller) with that permission;
 * - reading: the patient, or a care team member with that permission (the doctors who write them);
 * - marking as read: the patient only.
 * No access and no such patient / note both answer 404, like the other patient endpoints.
 */
@Service
public class RecommendationService {

    private static final String NOT_FOUND = "Recommendation not found";

    private final RecommendationRepository repository;
    private final PatientAccessRepository patientAccessRepository;
    private final HealthDataAccess access;

    public RecommendationService(RecommendationRepository repository, PatientAccessRepository patientAccessRepository,
            HealthDataAccess access) {
        this.repository = repository;
        this.patientAccessRepository = patientAccessRepository;
        this.access = access;
    }

    /** Newest first. Not @Transactional: the access check may write an audit row (see HealthDataAccess). */
    public PageResponse<RecommendationResponse> list(long viewerId, long patientId, int page, int size) {
        Pageable pageable = LogRules.page(page, size);
        access.checkCanRead(viewerId, patientId, PatientDataType.RECOMMENDATIONS);
        long total = repository.count(patientId);
        var items = repository.findPage(patientId, pageable.getPageSize(), pageable.getOffset()).stream()
                .map(RecommendationResponse::from)
                .toList();
        int totalPages = (int) ((total + size - 1) / size);
        return new PageResponse<>(items, page, size, total, totalPages);
    }

    /**
     * The clinician writes a note to the patient. The note itself records who wrote it and when (like a health log's
     * entered_by), so no separate audit row.
     */
    @Transactional
    public RecommendationResponse create(long clinicianId, long patientId, String message) {
        if (clinicianId == patientId
                || !patientAccessRepository.canAccess(clinicianId, patientId, PatientDataType.RECOMMENDATIONS.permission())) {
            throw new ResourceNotFoundException("Patient not found");
        }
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
}
