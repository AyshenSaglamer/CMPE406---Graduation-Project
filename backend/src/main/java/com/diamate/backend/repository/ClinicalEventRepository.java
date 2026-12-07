package com.diamate.backend.repository;

import java.time.Instant;
import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.entity.ClinicalEvent;

// Deleted rows are hidden by @SQLRestriction on the entity.
public interface ClinicalEventRepository extends LogRepository<ClinicalEvent> {

    // Uses ix_clinical_events_patient_time; "id desc" keeps pages stable.
    @Transactional(readOnly = true)
    @Query("""
            select e from ClinicalEvent e
            where e.patientId = :patientId and e.occurredAt >= :from and e.occurredAt < :to
            order by e.occurredAt desc, e.id desc""")
    Page<ClinicalEvent> findInRange(@Param("patientId") long patientId, @Param("from") Instant from,
            @Param("to") Instant to, Pageable pageable);

    // Both ids are required, so a record id from another patient is "not found".
    Optional<ClinicalEvent> findByIdAndPatientId(long id, long patientId);
}
