enum UserRole {
  patient,
  caregiver,
  doctor,
  // Web panel only: an admin manages accounts (and creates the doctors).
  admin,
}

extension UserRoleApi on UserRole {
  String get apiValue {
    switch (this) {
      case UserRole.patient:
        return 'PATIENT';

      case UserRole.caregiver:
        return 'CAREGIVER';

      case UserRole.doctor:
        return 'CLINICIAN';

      case UserRole.admin:
        return 'ADMIN';
    }
  }

  static UserRole? fromApi(String value) {
    switch (value) {
      case 'PATIENT':
        return UserRole.patient;

      case 'CAREGIVER':
        return UserRole.caregiver;

      case 'CLINICIAN':
        return UserRole.doctor;

      case 'ADMIN':
        return UserRole.admin;

      default:
        return null;
    }
  }

  /// Doctors and admins sign in on the web panel; patients and caregivers
  /// use the mobile app.
  bool get usesWebPanel => this == UserRole.doctor || this == UserRole.admin;
}
