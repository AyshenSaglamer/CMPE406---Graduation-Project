package com.diamate.backend.repository;

import java.time.LocalDate;
import java.util.Optional;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.entity.TreatmentPlan;

public interface TreatmentPlanRepository extends JpaRepository<TreatmentPlan, Long> {

    // The newest active plan: latest start date, a tie goes to the highest id. Uses ix_treatment_plans_patient.
    @Transactional(readOnly = true)
    Optional<TreatmentPlan> findFirstByPatientIdAndActiveTrueOrderByStartDateDescIdDesc(long patientId);

    /**
     * Takes a transaction-scoped advisory lock (released at commit or rollback; no row or table is locked), like
     * LogRepository.lockKey. replace() takes it before closing the active plans, so two PUTs for the same patient run
     * one after the other and cannot both leave an active plan.
     */
    @Query(value = "select count(*) from pg_advisory_xact_lock(hashtextextended(:key, 0))", nativeQuery = true)
    long lockPatientPlans(@Param("key") String key);

    /**
     * Closes every active plan of the patient. end_date is today, but never before the plan's own start_date
     * (ck_plan_dates), for a plan that starts in the future. Returns the number of plans closed.
     */
    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("""
            update TreatmentPlan p
            set p.active = false,
                p.endDate = case when p.startDate > :today then p.startDate else :today end
            where p.patientId = :patientId and p.active = true""")
    int closeActivePlans(@Param("patientId") long patientId, @Param("today") LocalDate today);
}
