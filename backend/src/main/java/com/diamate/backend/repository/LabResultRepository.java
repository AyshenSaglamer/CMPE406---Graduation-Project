package com.diamate.backend.repository;

import java.time.Instant;
import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.entity.LabResult;

// Deleted rows are hidden by @SQLRestriction on the entity.
public interface LabResultRepository extends LogRepository<LabResult> {

    // testType is optional (null = all types). Uses ix_lab_results_patient_type_time; "id desc" keeps pages stable.
    @Transactional(readOnly = true)
    @Query("""
            select l from LabResult l
            where l.patientId = :patientId and l.takenAt >= :from and l.takenAt < :to
              and (:testType is null or l.testType = :testType)
            order by l.takenAt desc, l.id desc""")
    Page<LabResult> findInRange(@Param("patientId") long patientId, @Param("testType") String testType,
            @Param("from") Instant from, @Param("to") Instant to, Pageable pageable);

    // Both ids are required, so a result id from another patient is "not found".
    Optional<LabResult> findByIdAndPatientId(long id, long patientId);
}
