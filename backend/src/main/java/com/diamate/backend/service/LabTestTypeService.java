package com.diamate.backend.service;

import java.util.List;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.response.LabTestTypeResponse;
import com.diamate.backend.repository.LabTestTypeRepository;

/** The lab test catalogue: reference data, readable by every logged-in user, not patient data (no audit). */
@Service
public class LabTestTypeService {

    private final LabTestTypeRepository repository;

    public LabTestTypeService(LabTestTypeRepository repository) {
        this.repository = repository;
    }

    @Transactional(readOnly = true)
    public List<LabTestTypeResponse> list() {
        return repository.findAllByOrderBySortOrderAsc().stream().map(LabTestTypeResponse::from).toList();
    }
}
