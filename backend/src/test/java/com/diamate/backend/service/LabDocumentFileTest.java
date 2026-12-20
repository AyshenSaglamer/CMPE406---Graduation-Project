package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockMultipartFile;

import com.diamate.backend.exception.InvalidFieldException;

class LabDocumentFileTest {

    private static MockMultipartFile file(String name, byte[] bytes) {
        return new MockMultipartFile("file", name, "application/octet-stream", bytes);
    }

    @Test
    void theTypeComesFromTheFirstBytesNotTheName() {
        byte[] png = { (byte) 0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n', 0 };

        LabDocumentFile checked = LabDocumentFile.check(file("rapor.pdf", png));

        assertThat(checked.contentType()).isEqualTo("image/png");
        assertThat(checked.fileName()).isEqualTo("rapor.png");
    }

    @Test
    void emptyTooLargeAndUnknownFilesAreRefused() {
        assertThatThrownBy(() -> LabDocumentFile.check(file("a.pdf", new byte[0])))
                .isInstanceOf(InvalidFieldException.class).hasMessageContaining("required");
        assertThatThrownBy(() -> LabDocumentFile.check(file("a.pdf", new byte[(int) LabDocumentFile.MAX_BYTES + 1])))
                .isInstanceOf(InvalidFieldException.class).hasMessageContaining("10 MB");
        assertThatThrownBy(() -> LabDocumentFile.check(file("a.html", "<html>".getBytes())))
                .isInstanceOf(InvalidFieldException.class).hasMessage(LabDocumentFile.WRONG_TYPE);
    }

    @Test
    void theNameIsCleaned() {
        assertThat(LabDocumentFile.cleanName("C:\\scans/../Tahlil Ocak.PDF", ".pdf")).isEqualTo("Tahlil Ocak.pdf");
        assertThat(LabDocumentFile.cleanName("a\"b;\r\nc.pdf", ".pdf")).isEqualTo("abc.pdf");
        assertThat(LabDocumentFile.cleanName(null, ".jpg")).isEqualTo("lab-report.jpg");
        assertThat(LabDocumentFile.cleanName("../..", ".pdf")).isEqualTo("lab-report.pdf");
        assertThat(LabDocumentFile.cleanName("ı".repeat(300) + ".pdf", ".pdf")).hasSize(LabDocumentFile.MAX_NAME_LENGTH);
    }
}
