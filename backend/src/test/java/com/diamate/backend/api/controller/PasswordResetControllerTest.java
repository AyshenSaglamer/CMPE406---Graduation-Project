package com.diamate.backend.api.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.web.server.ResponseStatusException;

import com.diamate.backend.api.dto.request.ResetPasswordRequest;
import com.diamate.backend.exception.InvalidFieldException;
import com.diamate.backend.repository.UserRepository;
import com.diamate.backend.security.ActiveAccountValidator;
import com.diamate.backend.security.ProblemDetailSecurityHandler;
import com.diamate.backend.security.SecurityConfig;
import com.diamate.backend.service.PasswordResetService;

@WebMvcTest(controllers = PasswordResetController.class,
        // Fixed, test-only key (base64 of "test-only-jwt-key-not-a-real-secret-0123456789"); the real one lives in .env.
        properties = "diamate.jwt.secret=dGVzdC1vbmx5LWp3dC1rZXktbm90LWEtcmVhbC1zZWNyZXQtMDEyMzQ1Njc4OQ==")
@Import({ SecurityConfig.class, ProblemDetailSecurityHandler.class, ActiveAccountValidator.class })
class PasswordResetControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private PasswordResetService service;

    @MockitoBean
    private UserRepository userRepository;

    @Test
    void forgotNeedsNoTokenAndAnswers204() throws Exception {
        send("forgot", "{\"email\":\"a@example.com\"}").andExpect(status().isNoContent());
        verify(service).requestCode("a@example.com");
    }

    @Test
    void forgotWithoutAMailServerIs503WithAReadableText() throws Exception {
        doThrow(new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "Not available")).when(service)
                .requestCode(any());
        send("forgot", "{\"email\":\"a@example.com\"}").andExpect(status().isServiceUnavailable())
                .andExpect(jsonPath("$.detail").value("Not available"));
    }

    @Test
    void resetPassesTheRequestOn() throws Exception {
        send("reset", "{\"email\":\"a@example.com\",\"code\":\"012345\",\"newPassword\":\"NewPass456\"}")
                .andExpect(status().isNoContent());
        verify(service).reset(new ResetPasswordRequest("a@example.com", "012345", "NewPass456"));
    }

    @Test
    void aWrongCodeIs400OnItsField() throws Exception {
        doThrow(new InvalidFieldException("code", "The code is wrong or has expired")).when(service).reset(any());
        send("reset", "{\"email\":\"a@example.com\",\"code\":\"012345\",\"newPassword\":\"NewPass456\"}")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.code").value("The code is wrong or has expired"));
    }

    @Test
    void invalidInputDoesNotReachTheService() throws Exception {
        send("forgot", "{\"email\":\"not-an-email\"}").andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.email").exists());
        send("reset", "{\"email\":\"a@example.com\",\"code\":\"12a\",\"newPassword\":\"short\"}")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.errors.code").exists())
                .andExpect(jsonPath("$.errors.newPassword").exists());
        verifyNoInteractions(service);
    }

    private ResultActions send(String path, String body) throws Exception {
        return mockMvc.perform(post("/api/v1/auth/password/" + path).contentType(MediaType.APPLICATION_JSON).content(body));
    }
}
