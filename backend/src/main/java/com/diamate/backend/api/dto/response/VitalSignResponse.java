package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;
import java.time.Instant;

import com.diamate.backend.entity.VitalSign;

public record VitalSignResponse(long id, long patientId, Instant measuredAt, Integer systolicMmhg,
        Integer diastolicMmhg, Integer heartRateBpm, BigDecimal weightKg, BigDecimal waistCm, String source,
        Long enteredBy, String notes, Instant createdAt, Instant updatedAt) {

    public static VitalSignResponse from(VitalSign v) {
        return new VitalSignResponse(v.getId(), v.getPatientId(), v.getMeasuredAt(), v.getSystolicMmhg(),
                v.getDiastolicMmhg(), v.getHeartRateBpm(), v.getWeightKg(), v.getWaistCm(), v.getSource().name(),
                v.getEnteredBy(), v.getNotes(), v.getCreatedAt(), v.getUpdatedAt());
    }
}
