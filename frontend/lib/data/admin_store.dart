import '../services/api_client.dart';
import 'log_store.dart' show parseApiDecimal, parseApiTime;

/// One page of a backend list (PageResponse).
class AdminPage<T> {
  final List<T> items;
  final int page;
  final int size;
  final int totalElements;
  final int totalPages;

  const AdminPage({
    required this.items,
    required this.page,
    required this.size,
    required this.totalElements,
    required this.totalPages,
  });

  bool get hasPrevious => page > 0;
  bool get hasNext => page + 1 < totalPages;

  /// The same page with [item] in place of the item with the same [id].
  AdminPage<T> replacing(T item, Object? Function(T) id) => AdminPage(
        items: [for (final i in items) id(i) == id(item) ? item : i],
        page: page,
        size: size,
        totalElements: totalElements,
        totalPages: totalPages,
      );

  factory AdminPage.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>) item,
  ) {
    return AdminPage(
      items: [
        for (final i in json['items'] as List<dynamic>)
          item(i as Map<String, dynamic>),
      ],
      page: (json['page'] as num).toInt(),
      size: (json['size'] as num).toInt(),
      totalElements: (json['totalElements'] as num).toInt(),
      totalPages: (json['totalPages'] as num).toInt(),
    );
  }
}

/// Backend role -> screen label.
const Map<String, String> adminRoleLabels = {
  'PATIENT': 'Patient',
  'CLINICIAN': 'Doctor',
  'CAREGIVER': 'Caregiver',
  'ADMIN': 'Admin',
};

/// An account as the admin sees it. Mirrors the backend AdminUserResponse:
///   { "id": 5, "firstName": "Elif", "lastName": "Demir",
///     "email": "elif@example.com", "role": "CLINICIAN", "active": true,
///     "demo": false, "createdAt": "...", "lastLoginAt": null }
/// Account data only: never health data, birth date or gender.
class AdminUser {
  final int id;
  final String firstName;
  final String lastName;

  /// Null for a caregiver's family member without a login.
  final String? email;
  final String role;
  final bool active;
  final bool demo;
  final DateTime? createdAt;
  final DateTime? lastLoginAt;

  const AdminUser({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.role,
    required this.active,
    this.demo = false,
    this.createdAt,
    this.lastLoginAt,
  });

  String get name => '$firstName $lastName';
  String get roleLabel => adminRoleLabels[role] ?? role;

  AdminUser withActive(bool value) => AdminUser(
        id: id,
        firstName: firstName,
        lastName: lastName,
        email: email,
        role: role,
        active: value,
        demo: demo,
        createdAt: createdAt,
        lastLoginAt: lastLoginAt,
      );

  factory AdminUser.fromJson(Map<String, dynamic> json) {
    return AdminUser(
      id: (json['id'] as num).toInt(),
      firstName: json['firstName'] as String,
      lastName: json['lastName'] as String,
      email: json['email'] as String?,
      role: json['role'] as String,
      active: json['active'] as bool? ?? false,
      demo: json['demo'] as bool? ?? false,
      createdAt:
          json['createdAt'] == null ? null : parseApiTime(json['createdAt']),
      lastLoginAt: json['lastLoginAt'] == null
          ? null
          : parseApiTime(json['lastLoginAt']),
    );
  }
}

/// A food_catalog row. Values are per 100 g. Mirrors AdminFoodResponse.
class AdminFood {
  final int id;

  /// Machine name the photo model answers with (e.g. apple_pie); fixed.
  final String name;
  final String displayName;
  final double? kcalPer100g;
  final double? carbsGPer100g;
  final double? proteinGPer100g;
  final double? fatGPer100g;
  final double? defaultServingG;
  final String? nutritionSource;
  final bool verified;

  const AdminFood({
    required this.id,
    required this.name,
    required this.displayName,
    this.kcalPer100g,
    this.carbsGPer100g,
    this.proteinGPer100g,
    this.fatGPer100g,
    this.defaultServingG,
    this.nutritionSource,
    required this.verified,
  });

  /// The backend refuses to verify a food without calories or carbs (409).
  bool get canBeVerified => kcalPer100g != null && carbsGPer100g != null;

  factory AdminFood.fromJson(Map<String, dynamic> json) {
    return AdminFood(
      id: (json['id'] as num).toInt(),
      name: json['name'] as String,
      displayName: json['displayName'] as String,
      kcalPer100g: parseApiDecimal(json['kcalPer100g']),
      carbsGPer100g: parseApiDecimal(json['carbsGPer100g']),
      proteinGPer100g: parseApiDecimal(json['proteinGPer100g']),
      fatGPer100g: parseApiDecimal(json['fatGPer100g']),
      defaultServingG: parseApiDecimal(json['defaultServingG']),
      nutritionSource: json['nutritionSource'] as String?,
      verified: json['verified'] as bool? ?? false,
    );
  }
}

/// The fields of the add / edit food form.
class FoodDraft {
  final String displayName;
  final double? kcalPer100g;
  final double? carbsGPer100g;
  final double? proteinGPer100g;
  final double? fatGPer100g;
  final double? defaultServingG;
  final String? nutritionSource;

  const FoodDraft({
    required this.displayName,
    this.kcalPer100g,
    this.carbsGPer100g,
    this.proteinGPer100g,
    this.fatGPer100g,
    this.defaultServingG,
    this.nutritionSource,
  });

  Map<String, dynamic> toJson() => {
        'displayName': displayName,
        'kcalPer100g': kcalPer100g,
        'carbsGPer100g': carbsGPer100g,
        'proteinGPer100g': proteinGPer100g,
        'fatGPer100g': fatGPer100g,
        'defaultServingG': defaultServingG,
        'nutritionSource': nutritionSource,
      };
}

/// One audit_logs row. Mirrors the backend AuditLogResponse.
class AuditEntry {
  final int id;
  final DateTime at;
  final int? userId;
  final int? patientId;
  final String action;
  final String? entityType;
  final String? entityId;
  final bool success;
  final Map<String, dynamic> details;
  final String? ipAddress;

  const AuditEntry({
    required this.id,
    required this.at,
    this.userId,
    this.patientId,
    required this.action,
    this.entityType,
    this.entityId,
    required this.success,
    this.details = const {},
    this.ipAddress,
  });

  factory AuditEntry.fromJson(Map<String, dynamic> json) {
    return AuditEntry(
      id: (json['id'] as num).toInt(),
      at: parseApiTime(json['at']),
      userId: (json['userId'] as num?)?.toInt(),
      patientId: (json['patientId'] as num?)?.toInt(),
      action: json['action'] as String,
      entityType: json['entityType'] as String?,
      entityId: json['entityId'] as String?,
      success: json['success'] as bool? ?? false,
      details: (json['details'] as Map<String, dynamic>?) ?? const {},
      ipAddress: json['ipAddress'] as String?,
    );
  }
}

class RoleCount {
  final String role;
  final int total;
  final int active;

  const RoleCount(this.role, this.total, this.active);
}

class ServiceState {
  final String name;
  final bool up;
  final int? responseTimeMs;

  const ServiceState(this.name, this.up, this.responseTimeMs);
}

/// GET /admin/system. Mirrors the backend SystemStatusResponse.
class SystemStatus {
  final DateTime checkedAt;
  final int usersTotal;
  final int usersActive;
  final List<RoleCount> byRole;
  final int foodsTotal;
  final int foodsVerified;
  final List<ServiceState> services;

  const SystemStatus({
    required this.checkedAt,
    required this.usersTotal,
    required this.usersActive,
    required this.byRole,
    required this.foodsTotal,
    required this.foodsVerified,
    required this.services,
  });

  factory SystemStatus.fromJson(Map<String, dynamic> json) {
    final users = json['users'] as Map<String, dynamic>;
    final foods = json['foods'] as Map<String, dynamic>;
    return SystemStatus(
      checkedAt: parseApiTime(json['checkedAt']),
      usersTotal: (users['total'] as num).toInt(),
      usersActive: (users['active'] as num).toInt(),
      byRole: [
        for (final r in users['byRole'] as List<dynamic>)
          RoleCount(
            (r as Map<String, dynamic>)['role'] as String,
            (r['total'] as num).toInt(),
            (r['active'] as num).toInt(),
          ),
      ],
      foodsTotal: (foods['total'] as num).toInt(),
      foodsVerified: (foods['verified'] as num).toInt(),
      services: [
        for (final s in json['services'] as List<dynamic>)
          ServiceState(
            (s as Map<String, dynamic>)['name'] as String,
            s['status'] == 'UP',
            (s['responseTimeMs'] as num?)?.toInt(),
          ),
      ],
    );
  }
}

/// The admin panel's calls (all ADMIN only on the backend):
///   POST  /api/v1/admin/clinicians
///   GET   /api/v1/admin/users?q=&role=&active=&page=&size=
///   PATCH /api/v1/admin/users/{id}/status
///   GET   /api/v1/admin/foods?q=&verified=&page=&size=
///   POST  /api/v1/admin/foods
///   PUT   /api/v1/admin/foods/{id}
///   PATCH /api/v1/admin/foods/{id}/verification
///   GET   /api/v1/admin/audit-logs?userId=&action=&success=&page=&size=
///   GET   /api/v1/admin/system
class AdminStore {
  AdminStore({ApiClient? api}) : _api = api ?? apiClient;

  final ApiClient _api;

  static const int pageSize = 50;

  static String _query(Map<String, Object?> params) {
    final parts = [
      for (final e in params.entries)
        if (e.value != null && '${e.value}'.isNotEmpty)
          '${e.key}=${Uri.encodeQueryComponent('${e.value}')}',
    ];
    return parts.isEmpty ? '' : '?${parts.join('&')}';
  }

  Future<AdminPage<AdminUser>> users({
    String? q,
    String? role,
    bool? active,
    int page = 0,
    int size = pageSize,
  }) async {
    final json = await _api.get('/admin/users${_query({
          'q': q?.trim(),
          'role': role,
          'active': active,
          'page': page,
          'size': size,
        })}') as Map<String, dynamic>;
    return AdminPage.fromJson(json, AdminUser.fromJson);
  }

  /// Opens a doctor's account with a temporary password the admin hands over.
  Future<AdminUser> createClinician({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
  }) async {
    final json = await _api.post('/admin/clinicians', body: {
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      'email': email.trim(),
      'password': password,
    }) as Map<String, dynamic>;
    return AdminUser.fromJson(json);
  }

  /// A disabled account cannot sign in and its tokens stop working at once.
  /// An admin cannot change their own account (409).
  Future<AdminUser> setActive(int userId, bool active) async {
    final json = await _api.patch('/admin/users/$userId/status',
        body: {'active': active}) as Map<String, dynamic>;
    return AdminUser.fromJson(json);
  }

  Future<AdminPage<AdminFood>> foods({
    String? q,
    bool? verified,
    int page = 0,
    int size = pageSize,
  }) async {
    final json = await _api.get('/admin/foods${_query({
          'q': q?.trim(),
          'verified': verified,
          'page': page,
          'size': size,
        })}') as Map<String, dynamic>;
    return AdminPage.fromJson(json, AdminFood.fromJson);
  }

  /// A new food is never verified; 409 if [name] is taken.
  Future<AdminFood> createFood(String name, FoodDraft draft) async {
    final json = await _api.post('/admin/foods',
        body: {'name': name.trim(), ...draft.toJson()}) as Map<String, dynamic>;
    return AdminFood.fromJson(json);
  }

  /// Changing calories, carbs or the serving clears verified.
  Future<AdminFood> updateFood(int foodId, FoodDraft draft) async {
    final json = await _api.put('/admin/foods/$foodId', body: draft.toJson())
        as Map<String, dynamic>;
    return AdminFood.fromJson(json);
  }

  Future<AdminFood> setFoodVerified(int foodId, bool verified) async {
    final json = await _api.patch('/admin/foods/$foodId/verification',
        body: {'verified': verified}) as Map<String, dynamic>;
    return AdminFood.fromJson(json);
  }

  /// Newest first; the backend covers the last 14 days by default.
  Future<AdminPage<AuditEntry>> auditLogs({
    int? userId,
    String? action,
    bool? success,
    int page = 0,
    int size = pageSize,
  }) async {
    final json = await _api.get('/admin/audit-logs${_query({
          'userId': userId,
          'action': action,
          'success': success,
          'page': page,
          'size': size,
        })}') as Map<String, dynamic>;
    return AdminPage.fromJson(json, AuditEntry.fromJson);
  }

  Future<SystemStatus> system() async {
    final json = await _api.get('/admin/system') as Map<String, dynamic>;
    return SystemStatus.fromJson(json);
  }
}

final adminStore = AdminStore();
