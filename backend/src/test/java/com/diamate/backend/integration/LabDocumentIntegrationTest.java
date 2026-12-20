package com.diamate.backend.integration;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Instant;
import java.time.temporal.ChronoUnit;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.mock.web.MockMultipartFile;

import com.diamate.backend.api.dto.request.CareInvitationRequest;
import com.diamate.backend.entity.Role;
import com.diamate.backend.exception.NotRecordOwnerException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.service.LabDocumentService;

/** Lab report files with the real database: V19's table, the bytea column, the care-team rules and the delete. */
class LabDocumentIntegrationTest extends PostgresIntegrationTest {

    private static final byte[] PDF = "%PDF-1.7\n1 0 obj << >> endobj\n%%EOF".getBytes();

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private LabDocumentService documents;

    private static MockMultipartFile pdf(String name) {
        return new MockMultipartFile("file", name, "application/pdf", PDF);
    }

    @Test
    void uploadListDownloadAndDelete() {
        long p = register("Pia", Role.PATIENT);
        Instant taken = Instant.now().minus(2, ChronoUnit.DAYS).truncatedTo(ChronoUnit.SECONDS);

        var saved = documents.upload(p, p, pdf("Tahlil Aralık.pdf"), taken);

        assertThat(saved.id()).isPositive();
        assertThat(saved.createdAt()).isNotNull();
        var page = documents.list(p, p, 0, 50);
        assertThat(page.items()).hasSize(1);
        assertThat(page.items().get(0).fileName()).isEqualTo("Tahlil Aralık.pdf");
        assertThat(page.items().get(0).takenAt()).isEqualTo(taken);
        assertThat(documents.file(p, p, saved.id()).getContent()).isEqualTo(PDF);

        documents.delete(p, p, saved.id());

        assertThat(documents.list(p, p, 0, 50).items()).isEmpty();
        assertThat(jdbc.queryForObject("SELECT count(*) FROM lab_documents WHERE id = ?", Long.class, saved.id()))
                .isZero();
    }

    @Test
    void aClinicianWithReportsSeesTheFileButCannotDeleteThePatientsUpload() {
        long p = register("Pia", Role.PATIENT);
        String doctorEmail = email("Doc");
        long doctor = registerWithEmail("Doc", Role.CLINICIAN, doctorEmail);
        share(p, doctor, doctorEmail,
                new CareInvitationRequest(null, true, false, false, false, true, false, false, null));
        var saved = documents.upload(p, p, pdf("a.pdf"), null);

        assertThat(documents.file(doctor, p, saved.id()).getContent()).isEqualTo(PDF);
        assertThatThrownBy(() -> documents.delete(doctor, p, saved.id()))
                .isInstanceOf(NotRecordOwnerException.class);
    }

    @Test
    void someoneOutsideTheCareTeamGets404() {
        long p = register("Pia", Role.PATIENT);
        long other = register("Ozan", Role.PATIENT);
        var saved = documents.upload(p, p, pdf("a.pdf"), null);

        assertThatThrownBy(() -> documents.file(other, p, saved.id())).isInstanceOf(ResourceNotFoundException.class);
        assertThatThrownBy(() -> documents.upload(other, p, pdf("b.pdf"), null))
                .isInstanceOf(ResourceNotFoundException.class);
    }

    @Test
    void theDatabaseRefusesAnUnknownContentType() {
        long p = register("Pia", Role.PATIENT);

        assertThatThrownBy(() -> jdbc.update("INSERT INTO lab_documents (patient_id, file_name, content_type, "
                + "size_bytes, content) VALUES (?, 'x.html', 'text/html', 3, ?)", p, new byte[] { 1, 2, 3 }))
                .hasMessageContaining("ck_lab_documents_content_type");
    }
}
