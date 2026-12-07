package com.diamate.backend.repository;

import java.time.LocalDate;
import java.util.Optional;

import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.entity.ClinicalNote;

// Deleted rows are hidden by @SQLRestriction on the entity.
public interface ClinicalNoteRepository extends JpaRepository<ClinicalNote, Long> {

    // Both dates are inclusive. Uses ix_clinical_notes_patient_date; "id desc" keeps pages stable.
    @Transactional(readOnly = true)
    @Query("""
            select n from ClinicalNote n
            where n.patientId = :patientId and n.visitDate >= :from and n.visitDate <= :to
            order by n.visitDate desc, n.id desc""")
    Page<ClinicalNote> findInRange(@Param("patientId") long patientId, @Param("from") LocalDate from,
            @Param("to") LocalDate to, Pageable pageable);

    // Both ids are required, so a record id from another patient is "not found".
    Optional<ClinicalNote> findByIdAndPatientId(long id, long patientId);
}
