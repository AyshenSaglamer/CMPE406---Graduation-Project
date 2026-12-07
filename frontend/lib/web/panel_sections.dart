import 'package:flutter/material.dart';

import '../models/user_role.dart';
import 'pages/admin/audit_log_page.dart';
import 'pages/admin/doctors_page.dart';
import 'pages/admin/food_catalog_page.dart';
import 'pages/admin/system_page.dart';
import 'pages/admin/users_page.dart';
import 'pages/alerts_page.dart';
import 'pages/patients_section.dart';
import 'pages/reports_page.dart';

/// One item of the web panel's side menu and the page it opens.
class PanelSection {
  const PanelSection({
    required this.title,
    required this.icon,
    required this.description,
    required this.builder,
  });

  final String title;
  final IconData icon;

  /// One line under the page title.
  final String description;

  final WidgetBuilder builder;
}

/// The side menu of [role]. Doctors follow their patients; admins manage
/// accounts and the app's data, and never see patients' health data.
/// Patients and caregivers have no web panel (empty list).
List<PanelSection> panelSectionsFor(UserRole role) {
  switch (role) {
    case UserRole.doctor:
      return _doctorSections;
    case UserRole.admin:
      return _adminSections;
    case UserRole.patient:
    case UserRole.caregiver:
      return const [];
  }
}

final _doctorSections = <PanelSection>[
  PanelSection(
    title: 'Patients',
    icon: Icons.people_alt_rounded,
    description: 'The patients who share their data with you.',
    builder: (_) => const PatientsSection(),
  ),
  PanelSection(
    title: 'Alerts',
    icon: Icons.notifications_active_rounded,
    description: 'Glucose alerts of your patients.',
    builder: (_) => const AlertsSection(),
  ),
  PanelSection(
    title: 'Reports',
    icon: Icons.description_rounded,
    description: 'Health reports of your patients.',
    builder: (_) => const ReportsPage(),
  ),
];

final _adminSections = <PanelSection>[
  PanelSection(
    title: 'Doctors',
    icon: Icons.medical_services_rounded,
    description: 'Doctor accounts. Doctors cannot register themselves.',
    builder: (_) => const DoctorsPage(),
  ),
  PanelSection(
    title: 'Users',
    icon: Icons.manage_accounts_rounded,
    description: 'Every account of the app.',
    builder: (_) => const UsersPage(),
  ),
  PanelSection(
    title: 'Food catalog',
    icon: Icons.restaurant_rounded,
    description: 'Foods and nutrition values used by the meal log.',
    builder: (_) => const FoodCatalogPage(),
  ),
  PanelSection(
    title: 'Audit log',
    icon: Icons.history_rounded,
    description: 'Who did what, and when.',
    builder: (_) => const AuditLogPage(),
  ),
  PanelSection(
    title: 'System',
    icon: Icons.monitor_heart_rounded,
    description: 'State of the app and its services.',
    builder: (_) => const SystemPage(),
  ),
];
