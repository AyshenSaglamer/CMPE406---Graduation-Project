package com.diamate.backend.service;

/**
 * The kinds of patient data the API returns, each with the care_relationships permission that shares it
 * (the permission names understood by the database function fn_can_access). The name is also written to the
 * audit log (VIEW_PATIENT_DATA).
 */
public enum PatientDataType {

    OVERVIEW("glucose"), // summary card: last glucose reading and open alerts
    GLUCOSE_LOGS("glucose"),
    INSULIN_LOGS("medications"), // there is no separate insulin flag: insulin is shared as "medications"
    MEAL_LOGS("meals"),
    ACTIVITY_LOGS("activity"),
    ALERTS("alerts"), // care_relationships.can_receive_alerts
    REPORTS("reports"), // care_relationships.can_view_reports: the AI summary (time in range, patterns, predictions)
    REMINDERS("medications"), // the medication plan and its Taken / Missed answers, shared like the insulin logs
    CLINICAL("reports"), // clinical reads (labs, vitals, screenings, conditions, events, notes, plan): can_view_reports

    // One entity type per clinical resource, for the audit rows of creates, updates and deletes: the ids of the
    // seven tables come from different sequences, so entity_id is only unambiguous with the type. Same permission.
    LAB_RESULTS("reports"),
    LAB_DOCUMENTS("reports"), // lab report files (PDF / photo) next to the values in lab_results
    VITAL_SIGNS("reports"),
    SCREENINGS("reports"),
    CLINICAL_EVENTS("reports"),
    CONDITIONS("reports"),
    CLINICAL_NOTES("reports"),
    TREATMENT_PLANS("reports"),

    // A doctor's notes to the patient. Only its audit name is used: any doctor on the care team may read them
    // (RecommendationService), so no data permission is checked for this type.
    RECOMMENDATIONS("recommend");

    private final String permission;

    PatientDataType(String permission) {
        this.permission = permission;
    }

    public String permission() {
        return permission;
    }
}
