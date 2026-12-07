package com.diamate.backend.entity;

/** Source of a lab result (CHECK on lab_results.source). LAB_IMPORT is not set by the API but exists in the data. */
public enum LabSource {
    MANUAL,
    CLINICIAN,
    LAB_IMPORT;

    public static LabSource from(ClinicalSource source) {
        return valueOf(source.name());
    }
}
