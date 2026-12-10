package com.diamate.backend.repository;

import java.util.List;

import org.springframework.data.jpa.repository.JpaRepository;

import com.diamate.backend.entity.AiFeedback;

public interface AiFeedbackRepository extends JpaRepository<AiFeedback, Long> {

    List<AiFeedback> findByMealLogId(long mealLogId);
}
