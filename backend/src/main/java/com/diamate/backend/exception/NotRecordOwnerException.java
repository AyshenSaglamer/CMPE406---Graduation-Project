package com.diamate.backend.exception;

/** 403. The record was entered by someone else, and only the person who entered it may change it. */
public class NotRecordOwnerException extends RuntimeException {

    public NotRecordOwnerException() {
        super("Only the person who entered this record can change it");
    }
}
