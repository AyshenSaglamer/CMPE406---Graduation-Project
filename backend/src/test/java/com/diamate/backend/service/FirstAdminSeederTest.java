package com.diamate.backend.service;

import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import com.diamate.backend.entity.Role;
import com.diamate.backend.repository.UserRepository;

/** The first ADMIN on an empty installation, from DIAMATE_ADMIN_EMAIL / DIAMATE_ADMIN_PASSWORD. */
@ExtendWith(MockitoExtension.class)
class FirstAdminSeederTest {

    @Mock
    private UserRepository users;

    @Mock
    private AuthService authService;

    @Test
    void createsTheAdminWhenThereIsNone() {
        when(users.existsByRole(Role.ADMIN)).thenReturn(false);

        seeder(" admin@example.com ", "Admin-Pass-8421").run(null);

        verify(authService).createFirstAdmin("DiaMate", "Admin", "admin@example.com", "Admin-Pass-8421");
    }

    @Test
    void anExistingAdminIsNeverTouched() {
        // Restarts and a changed variable do not reset anything: the password lives in the database after the first run.
        when(users.existsByRole(Role.ADMIN)).thenReturn(true);

        seeder("admin@example.com", "Admin-Pass-8421").run(null);

        verify(authService, never()).createFirstAdmin(anyString(), anyString(), anyString(), anyString());
    }

    @Test
    void withoutTheVariablesNothingIsCreated() {
        when(users.existsByRole(Role.ADMIN)).thenReturn(false); // only logged: nobody can manage doctors yet

        seeder("", "").run(null);
        seeder(null, null).run(null);

        verifyNoInteractions(authService);
    }

    @Test
    void onlyOneOfTheTwoVariablesStopsTheStart() {
        assertThatThrownBy(() -> seeder("admin@example.com", " ").run(null))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("DIAMATE_ADMIN_PASSWORD");
        assertThatThrownBy(() -> seeder("", "Admin-Pass-8421").run(null))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("DIAMATE_ADMIN_EMAIL");
        verifyNoInteractions(authService, users);
    }

    private FirstAdminSeeder seeder(String email, String password) {
        return new FirstAdminSeeder(new FirstAdminProperties(email, password, "DiaMate", "Admin"), users, authService);
    }
}
