package com.diamate.backend.repository;

import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.response.LabDocumentResponse;
import com.diamate.backend.entity.LabDocument;

public interface LabDocumentRepository extends JpaRepository<LabDocument, Long> {

    // Only the columns the list shows, never the file bytes. Uses ix_lab_documents_patient_time.
    @Transactional(readOnly = true)
    @Query(value = """
            select new com.diamate.backend.api.dto.response.LabDocumentResponse(d.id, d.patientId, d.fileName,
                d.contentType, d.sizeBytes, d.takenAt, d.uploadedBy, d.createdAt)
            from LabDocument d
            where d.patientId = :patientId
            order by d.createdAt desc, d.id desc""",
            countQuery = "select count(d) from LabDocument d where d.patientId = :patientId")
    Page<LabDocumentResponse> findSummaries(@Param("patientId") long patientId, Pageable pageable);

    // Both ids are required, so a document id from another patient is "not found".
    Optional<LabDocument> findByIdAndPatientId(long id, long patientId);
}
