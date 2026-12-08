package com.diamate.backend.repository;

import java.time.Instant;
import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.entity.VitalSign;

// Deleted rows are hidden by @SQLRestriction on the entity.
public interface VitalSignRepository extends LogRepository<VitalSign> {

    // Uses ix_vital_signs_patient_time; "id desc" keeps pages stable.
    @Transactional(readOnly = true)
    @Query("""
            select v from VitalSign v
            where v.patientId = :patientId and v.measuredAt >= :from and v.measuredAt < :to
            order by v.measuredAt desc, v.id desc""")
    Page<VitalSign> findInRange(@Param("patientId") long patientId, @Param("from") Instant from,
            @Param("to") Instant to, Pageable pageable);

    // Both ids are required, so a record id from another patient is "not found".
    Optional<VitalSign> findByIdAndPatientId(long id, long patientId);
}
