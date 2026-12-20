package com.diamate.backend.service;

import java.time.Clock;
import java.time.Instant;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.multipart.MultipartFile;

import com.diamate.backend.api.dto.response.LabDocumentResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.LabDocument;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.LabDocumentRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * Lab report files of one patient, with the rules of the lab results (LabResultService): written by the patient or a
 * clinician / caregiver with clinical_write, read by whoever may read the clinical data ("reports"), deleted only by
 * the person who uploaded it (or by the patient, when that person lost clinical write access).
 */
@Service
public class LabDocumentService {

    private static final String NOT_FOUND = "Lab document not found";

    private final LabDocumentRepository repository;
    private final HealthDataAccess access;
    private final Clock clock;

    public LabDocumentService(LabDocumentRepository repository, HealthDataAccess access, Clock clock) {
        this.repository = repository;
        this.access = access;
        this.clock = clock;
    }

    @Transactional
    public LabDocumentResponse upload(long viewerId, long patientId, MultipartFile file, Instant takenAt) {
        access.checkCanWriteClinical(viewerId, patientId);
        if (takenAt != null && takenAt.isAfter(clock.instant())) {
            throw new InvalidFieldException("takenAt", "Taken time must not be in the future");
        }
        LabDocumentFile checked = LabDocumentFile.check(file);
        LabDocument saved = repository.saveAndFlush(new LabDocument(patientId, checked.fileName(),
                checked.contentType(), checked.bytes(), takenAt, viewerId));
        access.recordCreate(viewerId, patientId, PatientDataType.LAB_DOCUMENTS, saved.getId());
        return LabDocumentResponse.from(saved);
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess).
    public PageResponse<LabDocumentResponse> list(long viewerId, long patientId, int page, int size) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return PageResponse.from(repository.findSummaries(patientId, LogRules.page(page, size)), d -> d);
    }

    /** The document with its bytes, for the download. Not @Transactional, like list(). */
    public LabDocument file(long viewerId, long patientId, long id) {
        access.checkCanRead(viewerId, patientId, PatientDataType.CLINICAL);
        return find(patientId, id);
    }

    @Transactional
    public void delete(long viewerId, long patientId, long id) {
        access.checkCanWriteClinical(viewerId, patientId);
        LabDocument document = find(patientId, id);
        access.checkCanChange(viewerId, patientId, document.getUploadedBy(), true);
        repository.delete(document);
        access.recordChange(viewerId, patientId, PatientDataType.LAB_DOCUMENTS, id, HealthLogChange.HEALTH_LOG_DELETED);
    }

    private LabDocument find(long patientId, long id) {
        return repository.findByIdAndPatientId(id, patientId)
                .orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
    }
}
