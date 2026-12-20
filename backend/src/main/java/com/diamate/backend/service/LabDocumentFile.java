package com.diamate.backend.service;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.util.Arrays;
import java.util.Locale;

import org.springframework.web.multipart.MultipartFile;

import com.diamate.backend.exception.InvalidFieldException;

/**
 * A lab report file checked before it is stored: a PDF, JPG or PNG, not empty, at most 10 MB. Problems are a 400 with
 * errors.file.
 *
 * The type is decided by the first bytes of the file, not by its name or declared type (phones often send
 * application/octet-stream). The file is stored as it is and only ever sent back as a download (never shown inline by
 * the API), so its content is not decoded here.
 *
 * The name is the one the phone sent, cleaned: only its last path part, no control characters, at most 120 characters,
 * and its extension made to match the detected type.
 */
record LabDocumentFile(byte[] bytes, String fileName, String contentType) {

    static final long MAX_BYTES = 10L * 1024 * 1024;

    static final int MAX_NAME_LENGTH = 120;

    static final String WRONG_TYPE = "The file must be a PDF, JPG or PNG";

    private static final byte[] PDF = { '%', 'P', 'D', 'F', '-' };
    private static final byte[] JPEG = { (byte) 0xFF, (byte) 0xD8, (byte) 0xFF };
    private static final byte[] PNG = { (byte) 0x89, 'P', 'N', 'G', '\r', '\n', 0x1A, '\n' };

    static LabDocumentFile check(MultipartFile file) {
        if (file == null || file.isEmpty()) {
            throw new InvalidFieldException("file", "A file is required");
        }
        if (file.getSize() > MAX_BYTES) {
            throw new InvalidFieldException("file", "The file must be at most 10 MB");
        }
        byte[] bytes;
        try {
            bytes = file.getBytes();
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
        String type;
        String extension;
        if (startsWith(bytes, PDF)) {
            type = "application/pdf";
            extension = ".pdf";
        } else if (startsWith(bytes, JPEG)) {
            type = "image/jpeg";
            extension = ".jpg";
        } else if (startsWith(bytes, PNG)) {
            type = "image/png";
            extension = ".png";
        } else {
            throw new InvalidFieldException("file", WRONG_TYPE);
        }
        return new LabDocumentFile(bytes, cleanName(file.getOriginalFilename(), extension), type);
    }

    /** "C:\\scans/../Tahlil Ocak.PDF" -> "Tahlil Ocak.pdf"; nothing usable -> "lab-report.pdf". */
    static String cleanName(String original, String extension) {
        String name = original == null ? "" : original;
        int slash = Math.max(name.lastIndexOf('/'), name.lastIndexOf('\\'));
        name = name.substring(slash + 1);
        name = name.codePoints()
                .filter(c -> !Character.isISOControl(c) && c != '"' && c != ';')
                .collect(StringBuilder::new, StringBuilder::appendCodePoint, StringBuilder::append)
                .toString()
                .strip();
        int dot = name.lastIndexOf('.');
        String base = dot > 0 ? name.substring(0, dot).strip() : name;
        if (base.isEmpty() || base.chars().allMatch(c -> c == '.')) {
            base = "lab-report";
        }
        int maxBase = MAX_NAME_LENGTH - extension.length();
        if (base.length() > maxBase) {
            base = base.substring(0, maxBase).strip();
        }
        return base + extension.toLowerCase(Locale.ROOT);
    }

    private static boolean startsWith(byte[] bytes, byte[] prefix) {
        return bytes.length >= prefix.length && Arrays.equals(bytes, 0, prefix.length, prefix, 0, prefix.length);
    }
}
