package com.diamate.backend.entity;

/** Source of a vital sign (CHECK on vital_signs.source). DEVICE is set when the app says the value came from a device. */
public enum VitalSource {
    MANUAL,
    CLINICIAN,
    DEVICE;

    public static VitalSource from(ClinicalSource source) {
        return valueOf(source.name());
    }
}
