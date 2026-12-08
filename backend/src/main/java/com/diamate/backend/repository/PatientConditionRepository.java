package com.diamate.backend.repository;

import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.entity.ConditionStatus;
import com.diamate.backend.entity.PatientCondition;

// Deleted rows are hidden by @SQLRestriction on the entity.
public interface PatientConditionRepository extends LogRepository<PatientCondition> {

    // status is optional (null = all). Newest first; uses ix_patient_conditions_patient; "id desc" keeps pages stable.
    @Transactional(readOnly = true)
    @Query("""
            select c from PatientCondition c
            where c.patientId = :patientId and (:status is null or c.status = :status)
            order by c.createdAt desc, c.id desc""")
    Page<PatientCondition> findByStatus(@Param("patientId") long patientId, @Param("status") ConditionStatus status,
            Pageable pageable);

    // Both ids are required, so a record id from another patient is "not found".
    Optional<PatientCondition> findByIdAndPatientId(long id, long patientId);
}
