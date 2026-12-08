package com.diamate.backend.service;

import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.diamate.backend.api.dto.response.AdminUserResponse;
import com.diamate.backend.api.dto.response.PageResponse;
import com.diamate.backend.api.dto.response.ProfileResponse;
import com.diamate.backend.entity.Role;
import com.diamate.backend.entity.User;
import com.diamate.backend.exception.AccountDisabledException;
import com.diamate.backend.exception.ResourceConflictException;
import com.diamate.backend.exception.ResourceNotFoundException;
import com.diamate.backend.repository.UserRepository;

@Service
public class UserService {

    private final UserRepository userRepository;
    private final AuditService auditService;

    public UserService(UserRepository userRepository, AuditService auditService) {
        this.userRepository = userRepository;
        this.auditService = auditService;
    }

    /**
     * The caller's own profile. The token is valid for up to an hour, so the account state is checked again here:
     * a user deactivated after logging in gets 403 instead of their data.
     */
    @Transactional(readOnly = true)
    public ProfileResponse getProfile(long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("User not found"));
        if (!user.isActive()) {
            throw new AccountDisabledException();
        }
        return ProfileResponse.from(user);
    }

    /**
     * For ADMIN only (enforced in AdminController): account data, no health data. Every filter is optional. q is
     * looked for in the email and in "first last", ignoring case; % and _ in it are plain characters. Oldest first.
     */
    @Transactional(readOnly = true)
    public PageResponse<AdminUserResponse> searchUsers(String q, Role role, Boolean active, int page, int size) {
        Pageable pageable = LogRules.page(page, size);
        String pattern = SearchText.likePattern(q);
        return PageResponse.from(userRepository.search(role, active, pattern, pageable), AdminUserResponse::from);
    }

    /**
     * For ADMIN only (enforced in AdminController): turns an account on or off. Off takes effect at once: the account
     * cannot log in (403) and the tokens it already has get 401 (ActiveAccountValidator). On brings back a stopped
     * account. Asking for the status the account
     * already has changes nothing; only a real change is audited.
     *
     * An admin cannot change their own status: switching yourself off by mistake would leave no way back through the
     * API (and switching yourself on is not needed: an inactive admin cannot call this).
     */
    @Transactional
    public AdminUserResponse changeStatus(long adminId, long userId, boolean active) {
        if (adminId == userId) {
            throw new ResourceConflictException("An administrator cannot change the status of their own account");
        }
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResourceNotFoundException("User not found"));
        if (user.isActive() != active) {
            user.changeActive(active); // @DynamicUpdate: only is_active is written
            auditService.accountStatusChanged(adminId, userId, active);
        }
        return AdminUserResponse.from(user);
    }
}
