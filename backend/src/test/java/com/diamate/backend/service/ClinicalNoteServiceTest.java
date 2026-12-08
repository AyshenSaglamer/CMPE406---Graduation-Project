package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.Page;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.api.dto.request.ClinicalNoteRequest;
import com.diamate.backend.entity.ClinicalNote;
import com.diamate.backend.entity.NoteType;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.ClinicalNoteRepository;
import com.diamate.backend.repository.PatientAccessRepository;

/** ClinicalNoteService with the real HealthDataAccess; the repository and the audit service are mocks. */
@ExtendWith(MockitoExtension.class)
class ClinicalNoteServiceTest {

    private static final long PATIENT = 5;
    private static final long CLINICIAN = 2;
    private static final long OTHER_CLINICIAN = 3;
    private static final Instant NOW = Instant.parse("2026-10-05T10:00:00Z");
    private static final LocalDate TODAY = LocalDate.parse("2026-10-05");
    private static final LocalDate EARLIER = LocalDate.parse("2026-09-01");

    @Mock
    private ClinicalNoteRepository repository;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private ClinicalNoteService service;

    @BeforeEach
    void setUp() {
        service = new ClinicalNoteService(repository, new HealthDataAccess(patientAccessRepository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
        // The patient writing their own data has a patient profile (HealthDataAccess.checkCanWriteClinical).
        lenient().when(patientAccessRepository.hasPatientProfile(PATIENT)).thenReturn(true);
    }

    @Test
    void createSetsTheClinicianAsAuthorAndAudits() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.saveAndFlush(any(ClinicalNote.class))).thenAnswer(call -> withId(call.getArgument(0), 100L));

        var response = service.create(CLINICIAN, PATIENT, request(EARLIER, EARLIER));

        assertThat(response.enteredBy()).isEqualTo(CLINICIAN);
        assertThat(response.noteType()).isEqualTo("IN_PERSON");
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CLINICAL_NOTES, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_CREATED);
    }

    @Test
    void nextVisitBeforeVisitIsRejected() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.create(CLINICIAN, PATIENT, request(EARLIER, EARLIER.minusDays(1))))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("nextVisitDate");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void futureVisitDateIsRejected() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.create(CLINICIAN, PATIENT, request(TODAY.plusDays(1), null)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("visitDate");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void visitDateBefore1900IsRejected() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.create(CLINICIAN, PATIENT, request(LocalDate.of(1899, 12, 31), null)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("visitDate");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void onlyAuthoringClinicianMayUpdate() {
        ClinicalNote note = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(note));
        when(patientAccessRepository.canAccess(OTHER_CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);

        assertThatThrownBy(() -> service.update(OTHER_CLINICIAN, PATIENT, 100L, request(EARLIER, null)))
                .isInstanceOf(NotRecordOwnerException.class);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void updateReplacesFieldsAndLeavesTheClinicianUnchanged() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        ClinicalNote note = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(note));
        when(repository.saveAndFlush(note)).thenReturn(note);

        var response = service.update(CLINICIAN, PATIENT, 100L,
                new ClinicalNoteRequest(EARLIER, NoteType.PHONE, "  called  ", null));

        assertThat(response.noteType()).isEqualTo("PHONE");
        assertThat(response.note()).isEqualTo("called");
        assertThat(response.enteredBy()).isEqualTo(CLINICIAN);
        assertThat(note.getClinicianId()).isEqualTo(CLINICIAN);
        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.CLINICAL_NOTES, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_UPDATED);
    }

    @Test
    void patientMayDeleteNoteOfClinicianWhoLostAccess() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(false);
        ClinicalNote note = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(note));

        service.delete(PATIENT, PATIENT, 100L);

        assertThat(note.getDeletedAt()).isEqualTo(NOW);
        verify(auditService).healthLogChanged(PATIENT, PATIENT, PatientDataType.CLINICAL_NOTES, 100L,
                AuditService.HealthLogChange.HEALTH_LOG_DELETED);
    }

    @Test
    void patientMayNotDeleteNoteOfClinicianWhoStillHasAccess() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        ClinicalNote note = stored(100L, CLINICIAN);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(note));

        assertThatThrownBy(() -> service.delete(PATIENT, PATIENT, 100L)).isInstanceOf(NotRecordOwnerException.class);
        assertThat(note.getDeletedAt()).isNull();
    }

    @Test
    void patientMayDeleteNoteWithoutClinician() {
        ClinicalNote note = new ClinicalNote(PATIENT, CLINICIAN);
        ReflectionTestUtils.setField(note, "clinicianId", null);
        withId(note, 100L);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.of(note));

        service.delete(PATIENT, PATIENT, 100L);

        assertThat(note.getDeletedAt()).isEqualTo(NOW);
    }

    @Test
    void missingNoteIs404() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.findByIdAndPatientId(100L, PATIENT)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.delete(CLINICIAN, PATIENT, 100L)).isInstanceOf(ResourceNotFoundException.class);
    }

    @Test
    void listWindowDefaultsToTheLast365DaysAsInclusiveUtcDates() {
        when(patientAccessRepository.canAccess(PATIENT, PATIENT, PatientDataType.CLINICAL.permission())).thenReturn(true);
        when(repository.findInRange(any(Long.class), any(), any(), any())).thenReturn(Page.empty());

        service.list(PATIENT, PATIENT, null, null, 0, 50);

        ArgumentCaptor<LocalDate> from = ArgumentCaptor.forClass(LocalDate.class);
        ArgumentCaptor<LocalDate> to = ArgumentCaptor.forClass(LocalDate.class);
        verify(repository).findInRange(any(Long.class), from.capture(), to.capture(), any());
        assertThat(to.getValue()).isEqualTo(TODAY);
        assertThat(from.getValue()).isEqualTo(TODAY.minusDays(365));
    }

    private static ClinicalNoteRequest request(LocalDate visitDate, LocalDate nextVisitDate) {
        return new ClinicalNoteRequest(visitDate, NoteType.IN_PERSON, "Review", nextVisitDate);
    }

    private static ClinicalNote stored(long id, long clinician) {
        ClinicalNote n = new ClinicalNote(PATIENT, clinician);
        n.update(EARLIER, NoteType.IN_PERSON, "Review", null);
        return withId(n, id);
    }

    private static ClinicalNote withId(ClinicalNote n, long id) {
        ReflectionTestUtils.setField(n, "id", id);
        return n;
    }
}
