package com.diamate.backend.api.controller;

import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.time.Instant;

import org.springframework.http.CacheControl;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RequestPart;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.servlet.support.ServletUriComponentsBuilder;

import com.diamate.backend.api.dto.response.LabDocumentResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.entity.LabDocument;
import com.diamate.backend.security.CurrentUser;
import com.diamate.backend.service.LabDocumentService;

/**
 * Lab report files of a patient (a PDF, or a photo of the paper report). The app reads the values on the phone and
 * saves them with the lab result endpoint; this keeps the original so it can be opened again. Same access as the lab
 * results: reading by the patient, or a clinician / caregiver whose ACTIVE relationship allows reports (404
 * otherwise); uploading by the patient, or a clinician / caregiver with clinical_write (404 otherwise); deleting only
 * by the uploader (403 otherwise).
 */
@RestController
@RequestMapping("/api/v1/patients/{patientId}/lab-documents")
public class LabDocumentController {

    private final LabDocumentService service;

    public LabDocumentController(LabDocumentService service) {
        this.service = service;
    }

    /**
     * multipart/form-data with a field "file": a PDF, JPG or PNG of at most 10 MB. Optional takenAt (ISO-8601, not in
     * the future): when the samples were taken. 201 + Location.
     */
    @PostMapping(consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    @PreAuthorize("hasAnyRole('PATIENT', 'CAREGIVER', 'CLINICIAN')")
    public ResponseEntity<LabDocumentResponse> upload(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @RequestPart("file") MultipartFile file, @RequestParam(required = false) Instant takenAt) {
        LabDocumentResponse saved = service.upload(CurrentUser.id(jwt), patientId, file, takenAt);
        URI location = ServletUriComponentsBuilder.fromCurrentRequest().path("/{id}")
                .buildAndExpand(saved.id()).toUri();
        return ResponseEntity.created(location).body(saved);
    }

    /** Newest upload first, without the file bytes. */
    @GetMapping
    public PageResponse<LabDocumentResponse> list(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "50") int size) {
        return service.list(CurrentUser.id(jwt), patientId, page, size);
    }

    /**
     * The file itself, always as a download (Content-Disposition: attachment), so a browser never runs an uploaded
     * file on the API's address; not cached, as it is health data.
     */
    @GetMapping("/{id}/file")
    public ResponseEntity<byte[]> file(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long id) {
        LabDocument document = service.file(CurrentUser.id(jwt), patientId, id);
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(document.getContentType()))
                .contentLength(document.getContent().length)
                .header(HttpHeaders.CONTENT_DISPOSITION, ContentDisposition.attachment()
                        .filename(document.getFileName(), StandardCharsets.UTF_8).build().toString())
                .header("X-Content-Type-Options", "nosniff")
                .cacheControl(CacheControl.noStore())
                .body(document.getContent());
    }

    /** Removed for good: 204. */
    @DeleteMapping("/{id}")
    @PreAuthorize("hasAnyRole('PATIENT', 'CAREGIVER', 'CLINICIAN')")
    public ResponseEntity<Void> delete(@AuthenticationPrincipal Jwt jwt, @PathVariable long patientId,
            @PathVariable long id) {
        service.delete(CurrentUser.id(jwt), patientId, id);
        return ResponseEntity.noContent().build();
    }
}
