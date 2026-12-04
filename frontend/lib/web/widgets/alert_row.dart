import 'package:flutter/material.dart';

import '../../data/alert_store.dart';
import '../../theme/app_theme.dart';
import '../pages/patients_page.dart' show timeAgo;

/// One glucose alert: what happened, when, its status, and the doctor's
/// actions ("Mark seen" for an OPEN alert, "Resolve" while not closed).
///
/// On the Alerts page [patientName] says whose alert it is and
/// [onOpenPatient] opens that patient's page.
class AlertRow extends StatelessWidget {
  const AlertRow({
    super.key,
    required this.alert,
    required this.busy,
    required this.onChange,
    this.patientName,
    this.onOpenPatient,
  });

  final PatientAlert alert;
  final bool busy;
  final ValueChanged<String> onChange;
  final String? patientName;
  final VoidCallback? onOpenPatient;

  static String statusLabel(String status) => switch (status) {
        PatientAlert.open => 'Open',
        PatientAlert.acknowledged => 'Seen',
        PatientAlert.resolved => 'Resolved',
        _ => 'Dismissed',
      };

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final color = a.isCritical ? DiaMateTheme.danger : DiaMateTheme.warning;
    final title = a.valueMgdl == null
        ? a.typeLabel
        : '${a.typeLabel} · ${a.valueMgdl!.round()} mg/dL';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(
            a.isClosed
                ? Icons.check_circle_outline_rounded
                : Icons.warning_amber_rounded,
            color: a.isClosed ? DiaMateTheme.textSecondary : color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (patientName != null)
                  InkWell(
                    onTap: onOpenPatient,
                    child: Text(
                      patientName!,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: DiaMateTheme.primary,
                      ),
                    ),
                  ),
                Text(
                  title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: DiaMateTheme.textPrimary),
                ),
                Text(
                  '${timeAgo(a.triggeredAt.toLocal())} · ${statusLabel(a.status)}',
                  style: const TextStyle(
                      fontSize: 12, color: DiaMateTheme.textSecondary),
                ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (!a.isClosed) ...[
            if (a.status == PatientAlert.open)
              TextButton(
                onPressed: () => onChange(PatientAlert.acknowledged),
                child: const Text('Mark seen'),
              ),
            TextButton(
              onPressed: () => onChange(PatientAlert.resolved),
              child: const Text('Resolve'),
            ),
          ],
        ],
      ),
    );
  }
}
