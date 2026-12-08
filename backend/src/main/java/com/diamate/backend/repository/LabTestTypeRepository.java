package com.diamate.backend.repository;

import java.util.List;

import org.springframework.data.jpa.repository.JpaRepository;

import com.diamate.backend.entity.LabTestType;

public interface LabTestTypeRepository extends JpaRepository<LabTestType, String> {

    List<LabTestType> findAllByOrderBySortOrderAsc();
}
