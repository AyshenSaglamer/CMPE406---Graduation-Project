package com.diamate.backend.repository;

import java.time.LocalDate;
import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.entity.Screening;
import com.diamate.backend.entity.ScreeningType;

// Deleted rows are hidden by @SQLRestriction on the entity.
public interface ScreeningRepository extends LogRepository<Screening> {

    // screeningType is optional (null = all types). Both dates are inclusive. Uses ix_screenings_patient_date;
    // "id desc" keeps pages stable.
    @Transactional(readOnly = true)
    @Query("""
            select s from Screening s
            where s.patientId = :patientId and s.performedOn >= :from and s.performedOn <= :to
              and (:screeningType is null or s.screeningType = :screeningType)
            order by s.performedOn desc, s.id desc""")
    Page<Screening> findInRange(@Param("patientId") long patientId, @Param("screeningType") ScreeningType screeningType,
            @Param("from") LocalDate from, @Param("to") LocalDate to, Pageable pageable);

    // Both ids are required, so a record id from another patient is "not found".
    Optional<Screening> findByIdAndPatientId(long id, long patientId);
}
