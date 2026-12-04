import 'package:flutter/material.dart';

import '../../data/patient_detail_store.dart';
import '../../data/patient_summary_store.dart';
import '../../data/recommendation_store.dart';
import 'patient_detail_page.dart';
import 'patients_page.dart';

/// The doctor panel's Patients section: the list, or one patient's details
/// with a way back to the list.
class PatientsSection extends StatefulWidget {
  const PatientsSection({
    super.key,
    this.summaryStore,
    this.detailStore,
    this.notesStore,
  });

  /// Default to the app's stores; tests pass their own.
  final PatientSummaryStore? summaryStore;
  final PatientDetailStore? detailStore;
  final RecommendationStore? notesStore;

  @override
  State<PatientsSection> createState() => _PatientsSectionState();
}

class _PatientsSectionState extends State<PatientsSection> {
  PatientSummary? open;

  @override
  Widget build(BuildContext context) {
    final current = open;
    if (current != null) {
      return PatientDetailPage(
        key: ValueKey(current.id),
        patientId: current.id,
        name: current.name,
        store: widget.detailStore,
        notesStore: widget.notesStore,
        onBack: () => setState(() => open = null),
      );
    }
    return PatientsPage(
      store: widget.summaryStore,
      onOpen: (patient) => setState(() => open = patient),
    );
  }
}
