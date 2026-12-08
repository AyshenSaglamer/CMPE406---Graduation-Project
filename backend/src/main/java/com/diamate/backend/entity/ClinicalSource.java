package com.diamate.backend.entity;

/**
 * Who a clinical record came from, for the tables whose source is only MANUAL or CLINICIAN (screenings, clinical
 * events, conditions) and as the server-side choice for the others. Never taken from the request: it follows the role
 * of the person who enters the record.
 */
public enum ClinicalSource {
    MANUAL,
    CLINICIAN;

    /** A clinician's entries are CLINICIAN; the patient's and the caregiver's are MANUAL. */
    public static ClinicalSource forRole(Role role) {
        return role == Role.CLINICIAN ? CLINICIAN : MANUAL;
    }
}
