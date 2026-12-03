import 'package:flutter/material.dart';

import '../models/user_role.dart';
import 'panel_placeholder_page.dart';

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
///
/// To build a page, replace its [PanelPlaceholderPage] with the real widget.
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
    builder: (_) => const PanelPlaceholderPage(planned: [
      'Patient list, patients at risk and with open alerts first',
      'Latest glucose, time in range and open alerts of each patient',
      'Patient details: glucose chart, meals, insulin, activity',
      'Notes and recommendations for the patient',
    ]),
  ),
  PanelSection(
    title: 'Alerts',
    icon: Icons.notifications_active_rounded,
    description: 'Glucose alerts of your patients.',
    builder: (_) => const PanelPlaceholderPage(planned: [
      'Open alerts of every patient, newest first',
      'Open the patient from an alert',
    ]),
  ),
  PanelSection(
    title: 'Reports',
    icon: Icons.description_rounded,
    description: 'Health reports of your patients.',
    builder: (_) => const PanelPlaceholderPage(planned: [
      'PDF / CSV health report of a patient for a chosen period',
    ]),
  ),
];

final _adminSections = <PanelSection>[
  PanelSection(
    title: 'Doctors',
    icon: Icons.medical_services_rounded,
    description: 'Doctor accounts. Doctors cannot register themselves.',
    builder: (_) => const PanelPlaceholderPage(planned: [
      'Add a doctor: name, email, temporary password',
      'List of doctors, disable an account',
    ]),
  ),
  PanelSection(
    title: 'Users',
    icon: Icons.manage_accounts_rounded,
    description: 'Every account of the app.',
    builder: (_) => const PanelPlaceholderPage(planned: [
      'Search and filter users by name, email, role and status',
      'Disable / enable an account',
    ]),
  ),
  PanelSection(
    title: 'Food catalog',
    icon: Icons.restaurant_rounded,
    description: 'Foods and nutrition values used by the meal log.',
    builder: (_) => const PanelPlaceholderPage(planned: [
      'Add and edit foods',
      'Mark nutrition values as verified',
    ]),
  ),
  PanelSection(
    title: 'Audit log',
    icon: Icons.history_rounded,
    description: 'Who did what, and when.',
    builder: (_) => const PanelPlaceholderPage(planned: [
      'Audit records filtered by user, action and result',
    ]),
  ),
  PanelSection(
    title: 'System',
    icon: Icons.monitor_heart_rounded,
    description: 'State of the app and its services.',
    builder: (_) => const PanelPlaceholderPage(planned: [
      'Number of users by role',
      'Backend, AI service and food vision service up or down',
    ]),
  ),
];
