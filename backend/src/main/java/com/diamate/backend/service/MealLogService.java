package com.diamate.backend.service;

import java.time.Clock;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.List;
import java.util.Locale;
import java.util.Optional;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.request.AiFeedbackRequest;
import com.diamate.backend.api.dto.request.MealLogRequest;
import com.diamate.backend.api.dto.response.MealLogResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.AiFeedback;
import com.diamate.backend.entity.MealLog;
import com.diamate.backend.entity.MealSource;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.AiFeedbackRepository;
import com.diamate.backend.repository.InsulinLogRepository;
import com.diamate.backend.repository.MealLogRepository;
import com.diamate.backend.service.AuditService.HealthLogChange;

/**
 * Meal logs of one patient (same pattern as GlucoseLogService). Shared with the care team under "meals".
 *
 * A new meal may bring aiFeedback: the foods the patient confirmed or corrected after a photo (an AI_PHOTO meal, or a
 * MANUAL one when they typed the food instead of picking a guess). They are
 * saved to ai_feedback (Food Vision contract 1.2) in the same transaction, linked to the meal and to the user who
 * entered it, so the photo model can be measured on real mistakes. A resent request (same clientUuid) saves nothing.
 */
@Service
public class MealLogService {

    private static final String NOT_FOUND = "Meal log not found";

    private final MealLogRepository repository;
    private final InsulinLogRepository insulinLogRepository;
    private final AiFeedbackRepository aiFeedbackRepository;
    private final HealthDataAccess access;
    private final Clock clock;

    public MealLogService(MealLogRepository repository, InsulinLogRepository insulinLogRepository,
            AiFeedbackRepository aiFeedbackRepository, HealthDataAccess access, Clock clock) {
        this.repository = repository;
        this.insulinLogRepository = insulinLogRepository;
        this.aiFeedbackRepository = aiFeedbackRepository;
        this.access = access;
        this.clock = clock;
    }

    @Transactional
    public CreateResult<MealLogResponse> create(long viewerId, long patientId, MealLogRequest request) {
        access.checkCanWrite(viewerId, patientId);
        LogRules.requireLogTime(request.eatenAt(), "eatenAt", clock);

        Optional<MealLog> existing = LogRules.existing(repository, patientId, request.clientUuid());
        if (existing.isPresent()) {
            return CreateResult.existing(MealLogResponse.from(existing.get()));
        }

        MealSource source = LogRules.mealSource(request.source(), MealSource.class);
        if (request.aiConfidence() != null && source != MealSource.AI_PHOTO) {
            throw new InvalidFieldException("aiConfidence", "AI confidence can only be sent with source AI_PHOTO");
        }
        List<AiFeedbackRequest> feedback = request.aiFeedback() == null ? List.of() : request.aiFeedback();
        MealLog log = new MealLog(patientId, request.clientUuid(), source, request.aiConfidence());
        apply(log, request);
        MealLog saved = LogRules.saveNew(repository, log);
        aiFeedbackRepository.saveAll(feedback.stream().map(item -> feedback(viewerId, saved.getId(), item)).toList());
        return CreateResult.created(MealLogResponse.from(saved));
    }

    private static AiFeedback feedback(long userId, long mealLogId, AiFeedbackRequest item) {
        String level = item.confidenceLevel() != null ? item.confidenceLevel()
                : item.confidence() >= 0.8 ? "HIGH" : item.confidence() >= 0.5 ? "MEDIUM" : "LOW";
        return new AiFeedback(userId, mealLogId, item.predictedFood(), fourDecimals(item.confidence()),
                level.toLowerCase(Locale.ROOT), !Boolean.FALSE.equals(item.isFood()), fourDecimals(item.foodScore()),
                item.correctedFood().strip(), item.modelVersion());
    }

    private static BigDecimal fourDecimals(Double value) {
        return value == null ? null : BigDecimal.valueOf(value).setScale(4, RoundingMode.HALF_UP);
    }

    // Not @Transactional: the access check may write an audit row in its own transaction (see HealthDataAccess);
    // the repository query has its own read-only transaction.
    public PageResponse<MealLogResponse> list(long viewerId, long patientId, Instant from, Instant to, int page,
            int size) {
        access.checkCanRead(viewerId, patientId, PatientDataType.MEAL_LOGS);
        LogRules.Window window = LogRules.window(from, to, page, size, clock);
        return PageResponse.from(repository.findInRange(patientId, window.from(), window.to(), window.pageable()),
                MealLogResponse::from);
    }

    // Not @Transactional, like list().
    public MealLogResponse get(long viewerId, long patientId, long logId) {
        access.checkCanRead(viewerId, patientId, PatientDataType.MEAL_LOGS);
        return MealLogResponse.from(find(patientId, logId));
    }

    /** source and aiConfidence of the request are ignored here: they are set once, when the meal is created. */
    @Transactional
    public MealLogResponse update(long viewerId, long patientId, long logId, MealLogRequest request) {
        access.checkCanWrite(viewerId, patientId);
        MealLog log = find(patientId, logId);
        LogRules.requireLogTime(request.eatenAt(), "eatenAt", clock);
        apply(log, request);
        MealLogResponse response = MealLogResponse.from(repository.saveAndFlush(log));
        access.recordChange(viewerId, patientId, PatientDataType.MEAL_LOGS, logId,
                HealthLogChange.HEALTH_LOG_UPDATED);
        return response;
    }

    @Transactional
    public void delete(long viewerId, long patientId, long logId) {
        access.checkCanWrite(viewerId, patientId);
        find(patientId, logId).markDeleted(clock.instant());
        access.recordChange(viewerId, patientId, PatientDataType.MEAL_LOGS, logId,
                HealthLogChange.HEALTH_LOG_DELETED);
        // Doses linked to this meal would keep pointing to a meal that no longer exists (and could not be saved
        // again with that link): same transaction, so the meal and the links change together.
        insulinLogRepository.unlinkMeal(logId);
    }

    private MealLog find(long patientId, long logId) {
        return repository.findByIdAndPatientId(logId, patientId)
                .orElseThrow(() -> new ResourceNotFoundException(NOT_FOUND));
    }

    private static void apply(MealLog log, MealLogRequest request) {
        log.update(request.mealType(), request.eatenAt(), LogRules.text(request.description()), request.carbsG(),
                request.caloriesKcal(), request.proteinG(), request.fatG(), LogRules.text(request.notes()));
    }
}
