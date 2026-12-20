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
import java.time.ZoneOffset;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.util.ReflectionTestUtils;

import com.diamate.backend.entity.LabDocument;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.LabDocumentRepository;
import com.diamate.backend.repository.PatientAccessRepository;

/** LabDocumentService with the real HealthDataAccess; the repositories and the audit service are mocks. */
@ExtendWith(MockitoExtension.class)
class LabDocumentServiceTest {

    private static final long PATIENT = 5;
    private static final long CLINICIAN = 2;
    private static final long STRANGER = 9;
    private static final Instant NOW = Instant.parse("2026-12-20T10:00:00Z");
    private static final byte[] PDF = "%PDF-1.7 lab".getBytes();

    @Mock
    private LabDocumentRepository repository;

    @Mock
    private PatientAccessRepository patientAccessRepository;

    @Mock
    private AuditService auditService;

    private LabDocumentService service;

    @BeforeEach
    void setUp() {
        service = new LabDocumentService(repository, new HealthDataAccess(patientAccessRepository, auditService),
                Clock.fixed(NOW, ZoneOffset.UTC));
        lenient().when(patientAccessRepository.hasPatientProfile(PATIENT)).thenReturn(true);
    }

    private static MockMultipartFile file(String name, byte[] bytes) {
        return new MockMultipartFile("file", name, "application/octet-stream", bytes);
    }

    private static LabDocument saved(LabDocument document, long id) {
        ReflectionTestUtils.setField(document, "id", id);
        return document;
    }

    @Test
    void patientUploadsAPdfAndItIsNotAudited() {
        when(repository.saveAndFlush(any(LabDocument.class))).thenAnswer(call -> saved(call.getArgument(0), 40L));

        var response = service.upload(PATIENT, PATIENT, file("Tahlil Ocak.PDF", PDF),
                Instant.parse("2026-12-18T07:30:00Z"));

        assertThat(response.id()).isEqualTo(40L);
        assertThat(response.fileName()).isEqualTo("Tahlil Ocak.pdf");
        assertThat(response.contentType()).isEqualTo("application/pdf");
        assertThat(response.sizeBytes()).isEqualTo(PDF.length);
        assertThat(response.uploadedBy()).isEqualTo(PATIENT);
        ArgumentCaptor<LabDocument> stored = ArgumentCaptor.forClass(LabDocument.class);
        verify(repository).saveAndFlush(stored.capture());
        assertThat(stored.getValue().getContent()).isEqualTo(PDF);
        verify(auditService, never()).healthLogChanged(any(Long.class), any(Long.class), any(), any(Long.class), any());
    }

    @Test
    void clinicianUploadIsAudited() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        when(repository.saveAndFlush(any(LabDocument.class))).thenAnswer(call -> saved(call.getArgument(0), 41L));

        service.upload(CLINICIAN, PATIENT, file("scan.jpg", new byte[] { (byte) 0xFF, (byte) 0xD8, (byte) 0xFF, 1 }),
                null);

        verify(auditService).healthLogChanged(CLINICIAN, PATIENT, PatientDataType.LAB_DOCUMENTS, 41L,
                AuditService.HealthLogChange.HEALTH_LOG_CREATED);
    }

    @Test
    void someoneWithoutClinicalWriteGets404AndNothingIsStored() {
        assertThatThrownBy(() -> service.upload(STRANGER, PATIENT, file("a.pdf", PDF), null))
                .isInstanceOf(ResourceNotFoundException.class);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void aFileThatIsNotAPdfOrPictureIsRefused() {
        assertThatThrownBy(() -> service.upload(PATIENT, PATIENT, file("virus.pdf", "MZ...".getBytes()), null))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("file");
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void aFutureTakenTimeIsRefused() {
        assertThatThrownBy(() -> service.upload(PATIENT, PATIENT, file("a.pdf", PDF), NOW.plusSeconds(3600)))
                .isInstanceOf(InvalidFieldException.class)
                .extracting("field").isEqualTo("takenAt");
    }

    @Test
    void anotherPatientsDocumentIsNotFound() {
        // fn_can_access answers true for the patient themself.
        when(patientAccessRepository.canAccess(PATIENT, PATIENT, "reports")).thenReturn(true);
        when(repository.findByIdAndPatientId(40L, PATIENT)).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.file(PATIENT, PATIENT, 40L)).isInstanceOf(ResourceNotFoundException.class);
    }

    @Test
    void readingNeedsTheReportsPermission() {
        when(patientAccessRepository.canAccess(STRANGER, PATIENT, "reports")).thenReturn(false);

        assertThatThrownBy(() -> service.file(STRANGER, PATIENT, 40L)).isInstanceOf(ResourceNotFoundException.class);
        verify(repository, never()).findByIdAndPatientId(any(Long.class), any(Long.class));
    }

    @Test
    void theUploaderDeletesForGood() {
        LabDocument document = saved(new LabDocument(PATIENT, "a.pdf", "application/pdf", PDF, null, PATIENT), 40L);
        when(repository.findByIdAndPatientId(40L, PATIENT)).thenReturn(Optional.of(document));

        service.delete(PATIENT, PATIENT, 40L);

        verify(repository).delete(document);
    }

    @Test
    void aClinicianCannotDeleteThePatientsUpload() {
        when(patientAccessRepository.canAccess(CLINICIAN, PATIENT, "clinical_write")).thenReturn(true);
        LabDocument document = saved(new LabDocument(PATIENT, "a.pdf", "application/pdf", PDF, null, PATIENT), 40L);
        when(repository.findByIdAndPatientId(40L, PATIENT)).thenReturn(Optional.of(document));

        assertThatThrownBy(() -> service.delete(CLINICIAN, PATIENT, 40L))
                .isInstanceOf(NotRecordOwnerException.class);
        verify(repository, never()).delete(any());
    }
}
