import '../utils/api_enums.dart';
import 'log_store.dart';

class InsulinRecord implements LogRecord {
  @override
  final int id;
  final double doseUnits;

  /// Display label, e.g. "Rapid-acting".
  final String type;

  /// Display label, e.g. "Pen".
  final String deliveryMethod;

  /// The medicine's name, e.g. "NovoRapid"; always set for type "Other".
  final String? productName;
  final DateTime administeredAt;

  const InsulinRecord({
    required this.id,
    required this.doseUnits,
    required this.type,
    required this.administeredAt,
    this.deliveryMethod = 'Other',
    this.productName,
  });

  @override
  DateTime get time => administeredAt;

  /// "NovoRapid" when a name was entered, else "Rapid-acting insulin".
  String get displayName {
    final name = productName;
    if (name != null && name.isNotEmpty) {
      return name;
    }
    return '$type insulin';
  }

  /// For reports: "Rapid-acting", "Rapid-acting · NovoRapid", or just the
  /// name ("Metformin") for type "Other".
  String get typeLabel {
    final name = productName;
    if (name == null || name.isEmpty) {
      return type;
    }
    return type == 'Other' ? name : '$type \u00b7 $name';
  }

  /// Mirrors the backend InsulinLogResponse.
  factory InsulinRecord.fromJson(Map<String, dynamic> json) {
    return InsulinRecord(
      id: (json['id'] as num).toInt(),
      doseUnits: parseApiDecimal(json['doseUnits']) ?? 0,
      type: labelForApiValue(
        insulinTypeOptions,
        json['insulinType'] as String?,
      ),
      deliveryMethod: labelForApiValue(
        insulinDeliveryOptions,
        json['deliveryMethod'] as String?,
      ),
      productName: json['productName'] as String?,
      administeredAt: parseApiTime(json['administeredAt']),
    );
  }
}

final insulinStore = LogStore<InsulinRecord>(
  resource: 'insulin-logs',
  fromJson: InsulinRecord.fromJson,
);
