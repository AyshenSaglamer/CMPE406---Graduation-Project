package com.diamate.backend.api.dto.request;

import java.math.BigDecimal;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.Size;

/**
 * Body of PUT: the new treatment plan. Limits equal the CHECKs of treatment_plans; the digits equal the column scales,
 * so an over-precise value is a 400 and is never rounded silently. targetGlucoseMin must be below targetGlucoseMax
 * (ck_plan_targets, checked in the service). All fields are optional.
 */
public record TreatmentPlanRequest(

        @Min(value = 40, message = "Target glucose minimum must be at least 40")
        @Max(value = 400, message = "Target glucose minimum must be at most 400")
        Integer targetGlucoseMin,

        @Min(value = 40, message = "Target glucose maximum must be at least 40")
        @Max(value = 400, message = "Target glucose maximum must be at most 400")
        Integer targetGlucoseMax,

        @DecimalMin(value = "5", message = "Target HbA1c must be at least 5")
        @DecimalMax(value = "12", message = "Target HbA1c must be at most 12")
        @Digits(integer = 2, fraction = 1, message = "Target HbA1c must have at most 1 decimal place")
        BigDecimal targetHba1cPct,

        @DecimalMin(value = "1", message = "Carb ratio must be at least 1")
        @DecimalMax(value = "150", message = "Carb ratio must be at most 150")
        @Digits(integer = 4, fraction = 1, message = "Carb ratio must have at most 1 decimal place")
        BigDecimal carbRatioGPerUnit,

        @DecimalMin(value = "5", message = "Correction factor must be at least 5")
        @DecimalMax(value = "500", message = "Correction factor must be at most 500")
        @Digits(integer = 4, fraction = 1, message = "Correction factor must have at most 1 decimal place")
        BigDecimal correctionFactorMgdlPerUnit,

        @DecimalMin(value = "0", message = "Basal units must be at least 0")
        @DecimalMax(value = "300", message = "Basal units must be at most 300")
        @Digits(integer = 4, fraction = 2, message = "Basal units must have at most 2 decimal places")
        BigDecimal basalUnitsPerDay,

        @Size(max = 200, message = "Prescribed insulin must be at most 200 characters")
        String prescribedInsulin,

        @Size(max = 2000, message = "Notes must be at most 2000 characters")
        String notes) {
}
