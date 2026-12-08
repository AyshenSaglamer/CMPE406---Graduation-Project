package com.diamate.backend.entity;

/** How a clinical note's visit took place (equals the CHECK of clinical_notes.note_type in V14). */
public enum NoteType {
    IN_PERSON,
    PHONE,
    REMOTE_REVIEW
}
