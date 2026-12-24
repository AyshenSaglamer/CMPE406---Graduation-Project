package com.diamate.backend.api.controller;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.diamate.backend.api.dto.request.ForgotPasswordRequest;
import com.diamate.backend.api.dto.request.ResetPasswordRequest;
import com.diamate.backend.service.PasswordResetService;

import jakarta.validation.Valid;

/** "Forgot password?" on the login screen. Public: the code from the email is the credential. */
@RestController
@RequestMapping("/api/v1/auth/password")
public class PasswordResetController {

    private final PasswordResetService passwordResetService;

    public PasswordResetController(PasswordResetService passwordResetService) {
        this.passwordResetService = passwordResetService;
    }

    // 204 whether or not the email has an account, so nobody can find out who uses DiaMate.
    @PostMapping("/forgot")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void forgot(@Valid @RequestBody ForgotPasswordRequest request) {
        passwordResetService.requestCode(request.email());
    }

    @PostMapping("/reset")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void reset(@Valid @RequestBody ResetPasswordRequest request) {
        passwordResetService.reset(request);
    }
}
