package com.diamate.backend.repository;

import org.springframework.data.jpa.repository.JpaRepository;

import com.diamate.backend.entity.PasswordResetCode;

/** Read and changed only while the user's row is locked (PasswordResetService). */
public interface PasswordResetCodeRepository extends JpaRepository<PasswordResetCode, Long> {
}
