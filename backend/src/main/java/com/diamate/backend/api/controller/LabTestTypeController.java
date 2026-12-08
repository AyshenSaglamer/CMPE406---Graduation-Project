package com.diamate.backend.api.controller;

import java.util.List;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.diamate.backend.api.dto.response.LabTestTypeResponse;
import com.diamate.backend.service.LabTestTypeService;

/** The lab test catalogue (codes, names, units, typical targets). Any logged-in user; it is not patient data. */
@RestController
@RequestMapping("/api/v1/lab-test-types")
public class LabTestTypeController {

    private final LabTestTypeService service;

    public LabTestTypeController(LabTestTypeService service) {
        this.service = service;
    }

    /** Ordered as the catalogue's sort order. */
    @GetMapping
    public List<LabTestTypeResponse> list() {
        return service.list();
    }
}
