package com.diamate.backend.api.dto.response;

import java.math.BigDecimal;

import com.diamate.backend.entity.LabTestType;

public record LabTestTypeResponse(String code, String displayNameTr, String displayNameEn, String category,
        String defaultUnit, BigDecimal targetMin, BigDecimal targetMax, String targetNote) {

    public static LabTestTypeResponse from(LabTestType t) {
        return new LabTestTypeResponse(t.getCode(), t.getDisplayNameTr(), t.getDisplayNameEn(), t.getCategory(),
                t.getDefaultUnit(), t.getTargetMin(), t.getTargetMax(), t.getTargetNote());
    }
}
