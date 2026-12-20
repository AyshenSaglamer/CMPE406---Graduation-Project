import 'package:flutter/material.dart';
import '../data/activity_store.dart';
import '../data/alert_store.dart';
import '../data/glucose_store.dart';
import '../data/glucose_targets.dart';
import '../data/insulin_store.dart';
import '../data/meal_store.dart';
import '../data/offline_queue.dart';
import '../data/recommendation_store.dart';
import '../data/reminder_store.dart';
import '../navigation/session_navigation.dart';
import '../services/api_exception.dart';
import '../services/auth_service.dart';
import '../utils/form_helpers.dart';
import '../utils/greeting.dart';
import 'activity_entry_screen.dart';
import 'ai_assistant_screen.dart';
import 'care_team_screen.dart';
import 'csv_import_screen.dart';
import 'doctor_notes_screen.dart';
import 'food_memory_screen.dart';
import 'glucose_chart_screen.dart';
import 'glucose_entry_screen.dart';
import 'insulin_entry_screen.dart';
import 'insulin_history_screen.dart';
import 'lab_results_screen.dart';
import 'meal_entry_screen.dart';
import 'offline_mode_screen.dart';
import 'patient_alerts_screen.dart';
import 'pdf_report_screen.dart';
import 'reminder_screen.dart';
import '../widgets/ai_chat_button.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int selectedIndex = 0;
  final List<Widget> pages = const [
    _HomeTab(),
    GlucoseChartScreen(),
    _EmptyAddTab(),
    ReminderScreen(),
    _MoreTab(),
  ];
  @override
  void initState() {
    super.initState();
    _loadRecords();
    _sendOfflineLogs();
    final id = authService.currentUser?.id;
    if (id != null) {
      glucoseTargets.load(id);
    }
  }

  /// Logs saved on the phone while offline (maybe in an earlier session)
  /// are sent as soon as the patient opens the app.
  Future<void> _sendOfflineLogs() async {
    final id = authService.currentUser?.id;
    if (id == null) {
      return;
    }

    await offlineQueue.restore();
    if (offlineQueue.forPatient(id).any((p) => p.error == null)) {
      await offlineQueue.sync(id);
    }
  }

  /// Loads the last 14 days of glucose, insulin, meal and activity logs.
  Future<void> _loadRecords() async {
    try {
      await Future.wait([
        glucoseStore.load(),
        insulinStore.load(),
        mealStore.load(),
        activityStore.load(),
      ]);
    } on ApiException catch (e) {
      if (!mounted || e.statusCode == 401) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load your records: ${e.message}')),
      );
    }
  }

  void _onNavigationSelected(int index) {
    if (index == 2) {
      _showAddRecordSheet();
      return;
    }
    setState(() {
      selectedIndex = index;
    });
  }

  void _showAddRecordSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return const _AddRecordSheet();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: const AiChatButton(),
      body: SafeArea(child: pages[selectedIndex]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: _onNavigationSelected,
        height: 76,
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFE8F3FF),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.show_chart_outlined),
            selectedIcon: Icon(Icons.show_chart_rounded),
            label: 'Chart',
          ),
          NavigationDestination(
            icon: Icon(Icons.add_rounded),
            selectedIcon: Icon(Icons.add_rounded),
            label: 'Add',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_none_rounded),
            selectedIcon: Icon(Icons.notifications_rounded),
            label: 'Reminders',
          ),
          NavigationDestination(
            icon: Icon(Icons.more_horiz_rounded),
            selectedIcon: Icon(Icons.more_horiz_rounded),
            label: 'More',
          ),
        ],
      ),
    );
  }
}

/// "2 entries saved on this phone" while logs made offline wait to be sent;
/// nothing when the queue is empty. Opens Offline Mode.
class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: offlineQueue,
      builder: (context, _) {
        final id = authService.currentUser?.id;
        final logs = id == null ? const [] : offlineQueue.forPatient(id);

        if (logs.isEmpty) {
          return const SizedBox.shrink();
        }

        final failed = logs.where((p) => p.error != null).length;
        final count = logs.length;

        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Material(
            color: const Color(0xFFFFF3DF),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const OfflineModeScreen()),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      offlineQueue.isSyncing
                          ? Icons.sync_rounded
                          : Icons.cloud_upload_outlined,
                      color: const Color(0xFFF0A126),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        failed > 0
                            ? '$failed of $count saved '
                                '${count == 1 ? 'entry needs' : 'entries need'} '
                                'your attention.'
                            : count == 1
                                ? '1 entry saved on this phone, waiting to sync.'
                                : '$count entries saved on this phone, '
                                    'waiting to sync.',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF7A5414),
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Color(0xFFB88A3B),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The patient's open hypo / hyper alerts (GET /patients/{id}/alerts).
/// Reloads when a glucose reading changes; opens My Alerts.
class _MyAlertsCard extends StatefulWidget {
  const _MyAlertsCard();

  @override
  State<_MyAlertsCard> createState() => _MyAlertsCardState();
}

class _MyAlertsCardState extends State<_MyAlertsCard> {
  int? openCount;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    glucoseStore.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    glucoseStore.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final id = authService.currentUser?.id;
    if (id == null) {
      return;
    }

    try {
      final count = await alertStore.openAlertCount(id);
      if (mounted) {
        setState(() {
          openCount = count;
          failed = false;
        });
      }
    } on ApiException {
      if (mounted) {
        setState(() {
          failed = true;
        });
      }
    }
  }

  Future<void> _open() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PatientAlertsScreen()),
    );
    if (mounted) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = openCount;
    final hasOpen = (count ?? 0) > 0;
    final color = hasOpen ? const Color(0xFFE85D75) : const Color(0xFF35B779);

    final String text;
    if (failed) {
      text = 'Alerts could not be loaded. Tap to open.';
    } else if (count == null) {
      text = 'Checking your alerts…';
    } else if (count == 0) {
      text = 'No open alerts. Your readings look in range.';
    } else {
      text = count == 1
          ? '1 open alert: tap to see what to do.'
          : '$count open alerts: tap to see what to do.';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _open,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: hasOpen ? color : const Color(0xFFE9EEF5),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  hasOpen
                      ? Icons.notifications_active_outlined
                      : Icons.check_circle_outline_rounded,
                  color: color,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'My Alerts',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        text,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              hasOpen ? FontWeight.w700 : FontWeight.w400,
                          color: hasOpen ? color : const Color(0xFF718096),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF9AA8B7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Notes from the patient's doctors (written on the web panel). Hidden until
/// there is at least one note, so a patient without a doctor sees nothing;
/// highlighted while some are unread.
class _DoctorNotesCard extends StatefulWidget {
  const _DoctorNotesCard();

  @override
  State<_DoctorNotesCard> createState() => _DoctorNotesCardState();
}

class _DoctorNotesCardState extends State<_DoctorNotesCard> {
  int total = 0;
  int unread = 0;
  Recommendation? latest;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = authService.currentUser?.id;
    if (id == null) {
      return;
    }

    try {
      final notes = await recommendationStore.list(id);
      if (mounted) {
        setState(() {
          total = notes.length;
          unread = notes.where((n) => !n.isRead).length;
          latest = notes.isEmpty ? null : notes.first;
        });
      }
    } on ApiException {
      // Not shown: the card simply stays hidden.
    }
  }

  Future<void> _open() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DoctorNotesScreen()),
    );
    if (mounted) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = latest;
    if (total == 0 || note == null) {
      return const SizedBox.shrink();
    }

    const blue = Color(0xFF168AF7);
    final hasNew = unread > 0;
    final text = hasNew
        ? (unread == 1
            ? '1 new note from ${note.doctorName}'
            : '$unread new notes from your doctor')
        : 'Latest from ${note.doctorName}: ${note.message}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _open,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: hasNew ? blue : const Color(0xFFE9EEF5),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.medical_services_outlined, color: blue),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Doctor Notes',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              hasNew ? FontWeight.w700 : FontWeight.w400,
                          color: hasNew ? blue : const Color(0xFF718096),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF9AA8B7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens Food Memory (Smart Food Memory analyses of the meals). Always shown:
/// the screen itself explains when there are too few meals.
class _FoodMemoryCard extends StatelessWidget {
  const _FoodMemoryCard();

  @override
  Widget build(BuildContext context) {
    const orange = Color(0xFFF0A126);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          key: const Key('home-food-memory'),
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const FoodMemoryScreen()),
          ),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE9EEF5)),
            ),
            child: const Row(
              children: [
                Icon(Icons.restaurant_menu_rounded, color: orange),
                SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Food Memory',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'What changed in your meals, and glucose around them',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF718096),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF9AA8B7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeTab extends StatelessWidget {
  const _HomeTab();
  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, AiChatButton.scrollClearance),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(),
          const SizedBox(height: 18),
          _buildTodayCard(context),
          const SizedBox(height: 14),
          const _OfflineBanner(),
          const _MyAlertsCard(),
          const _DoctorNotesCard(),
          const _FoodMemoryCard(),
          // ----------------------------
          // HEALTH METRICS
          // ----------------------------
          ListenableBuilder(
            listenable: Listenable.merge([
              glucoseStore,
              glucoseTargets,
              insulinStore,
              mealStore,
              activityStore,
            ]),
            builder: (context, child) {
              final latestGlucose = glucoseStore.latest;
              final glucoseStatus = latestGlucose == null
                  ? null
                  : glucoseTargets.statusOf(latestGlucose.value);

              final insulinToday = insulinStore.today.fold<double>(
                0,
                (sum, r) => sum + r.doseUnits,
              );

              final mealsToday = mealStore.today;
              final carbsToday = mealsToday.fold<double>(
                0,
                (sum, r) => sum + (r.carbsG ?? 0),
              );

              final activityToday = activityStore.today.fold<double>(
                0,
                (sum, r) => sum + (r.durationMinutes ?? 0),
              );

              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _DashboardMetricCard(
                          icon: Icons.water_drop_rounded,
                          iconBackground: const Color(0xFFFFEEF1),
                          iconColor: const Color(0xFFE95D76),
                          title: 'Glucose',
                          value: latestGlucose == null
                              ? '\u2014'
                              : formatNumber(latestGlucose.value),
                          valueColor: glucoseStatus == null ||
                                  glucoseStatus == GlucoseReadingStatus.inRange
                              ? null
                              : glucoseReadingStatusColor(glucoseStatus),
                          unit: 'mg/dL',
                          // Low / high at a glance: the number alone (55 or
                          // 158) does not say whether to act.
                          footer: glucoseStatus == null
                              ? 'No reading'
                              : '${glucoseStatusLabel(glucoseStatus)} \u00b7 latest',
                          footerColor: glucoseStatus == null
                              ? const Color(0xFF9AA8B7)
                              : glucoseReadingStatusColor(glucoseStatus),
                          onTap: () {
                            _open(context, const GlucoseEntryScreen());
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _DashboardMetricCard(
                          icon: Icons.medication_rounded,
                          iconBackground: const Color(0xFFF0ECFF),
                          iconColor: const Color(0xFF765BD4),
                          title: 'Insulin',
                          value: formatNumber(insulinToday),
                          unit: 'units',
                          footer: 'Today',
                          footerColor: const Color(0xFF765BD4),
                          onTap: () {
                            _open(context, const InsulinHistoryScreen());
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _DashboardMetricCard(
                          icon: Icons.restaurant_rounded,
                          iconBackground: const Color(0xFFFFF2E2),
                          iconColor: const Color(0xFFF0A126),
                          title: 'Meals',
                          value: '${mealsToday.length}',
                          unit: 'today',
                          footer: mealsToday.isEmpty
                              ? 'No meals yet'
                              : '${formatNumber(carbsToday)} g carbs',
                          footerColor: const Color(0xFFF0A126),
                          onTap: () {
                            _open(context, const MealEntryScreen());
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _DashboardMetricCard(
                          icon: Icons.directions_run_rounded,
                          iconBackground: const Color(0xFFEAF8EE),
                          iconColor: const Color(0xFF35B779),
                          title: 'Activity',
                          value: formatNumber(activityToday),
                          unit: 'min',
                          footer: 'Today',
                          footerColor: const Color(0xFF35B779),
                          onTap: () {
                            _open(context, const ActivityEntryScreen());
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 22),
          // ----------------------------
          // QUICK ACTIONS
          // ----------------------------
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Quick Actions',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton(
                onPressed: () {
                  _open(context, const GlucoseChartScreen());
                },
                child: const Text('View Chart'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.water_drop_rounded,
                  iconColor: const Color(0xFFE95D76),
                  background: const Color(0xFFFFEEF1),
                  title: 'Glucose',
                  onTap: () {
                    _open(context, const GlucoseEntryScreen());
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.restaurant_rounded,
                  iconColor: const Color(0xFFF0A126),
                  background: const Color(0xFFFFF2E2),
                  title: 'Meal',
                  onTap: () {
                    _open(context, const MealEntryScreen());
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.medication_rounded,
                  iconColor: const Color(0xFF765BD4),
                  background: const Color(0xFFF0ECFF),
                  title: 'Insulin',
                  onTap: () {
                    _open(context, const InsulinEntryScreen());
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.biotech_rounded,
                  iconColor: labAccent,
                  background: labAccentLight,
                  title: 'Labs',
                  onTap: () {
                    _open(context, const LabResultsScreen());
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _buildAssistantCard(context),
          const SizedBox(height: 22),
          // ----------------------------
          // RECENT ACTIVITY
          // ----------------------------
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Recent Activity',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton(
                onPressed: () {
                  _open(context, const GlucoseChartScreen());
                },
                child: const Text('View all'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ListenableBuilder(
            listenable: Listenable.merge([
              glucoseStore,
              insulinStore,
              mealStore,
              activityStore,
            ]),
            builder: (context, child) {
              final cards = <Widget>[];

              final glucose = glucoseStore.latest;
              if (glucose != null) {
                cards.add(
                  _RecentActivityCard(
                    icon: Icons.water_drop_rounded,
                    iconBackground: const Color(0xFFFFEEF1),
                    iconColor: const Color(0xFFE95D76),
                    title: 'Blood Glucose',
                    subtitle:
                        '${glucose.measurementTime} \u2022 ${formatRelativeDay(glucose.dateTime)}',
                    value: '${formatNumber(glucose.value)} mg/dL',
                  ),
                );
              }

              final insulin = insulinStore.latest;
              if (insulin != null) {
                cards.add(
                  _RecentActivityCard(
                    icon: Icons.medication_rounded,
                    iconBackground: const Color(0xFFF0ECFF),
                    iconColor: const Color(0xFF765BD4),
                    title: insulin.displayName,
                    subtitle: formatRelativeDay(insulin.administeredAt),
                    value: '${formatNumber(insulin.doseUnits)} units',
                    onTap: () {
                      _open(context, const InsulinHistoryScreen());
                    },
                  ),
                );
              }

              final meal = mealStore.latest;
              if (meal != null) {
                cards.add(
                  _RecentActivityCard(
                    icon: Icons.restaurant_rounded,
                    iconBackground: const Color(0xFFFFF2E2),
                    iconColor: const Color(0xFFF0A126),
                    title: meal.mealType,
                    subtitle: formatRelativeDay(meal.eatenAt),
                    value: meal.carbsG == null
                        ? '\u2014'
                        : '${formatNumber(meal.carbsG!)} g',
                  ),
                );
              }

              final activity = activityStore.latest;
              if (activity != null) {
                cards.add(
                  _RecentActivityCard(
                    icon: Icons.directions_run_rounded,
                    iconBackground: const Color(0xFFEAF8EE),
                    iconColor: const Color(0xFF35B779),
                    title: activity.activityType,
                    subtitle: formatRelativeDay(activity.startedAt),
                    value: activity.durationMinutes == null
                        ? '\u2014'
                        : '${formatNumber(activity.durationMinutes!)} min',
                  ),
                );
              }

              if (cards.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No records in the last 14 days yet.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF718096)),
                  ),
                );
              }

              return Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    cards[i],
                  ],
                ],
              );
            },
          ),
          const _NextReminderCard(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: const Color(0xFFE9F4FF),
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(
            Icons.person_rounded,
            color: Color(0xFF168AF7),
            size: 26,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greetingFor(authService.currentUser),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 3),
              const Text(
                'Let’s take care of your health today.',
                style: TextStyle(fontSize: 13, color: Color(0xFF718096)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTodayCard(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFDDFBB9), Color(0xFFF1FCDD)],
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 15,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: const _TodayReminders(),
    );
  }

  Widget _buildAssistantCard(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFE9FA), Color(0xFFF6EFFF)],
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.smart_toy_rounded,
              size: 30,
              color: Color(0xFF8B62D6),
            ),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Need a little help?',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 4),
                Text(
                  'Talk to your DiaMate Assistant.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF786B84)),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AiAssistantScreen()),
              );
            },
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(88, 42),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: const Color(0xFF20202B),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'Open',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// The patient's next reminder (rest of today, else the coming days), read
/// from the reminders API. Hidden when there is none or it cannot be loaded;
/// tapping it opens the Reminders tab.
class _NextReminderCard extends StatefulWidget {
  const _NextReminderCard();

  @override
  State<_NextReminderCard> createState() => _NextReminderCardState();
}

class _NextReminderCardState extends State<_NextReminderCard> {
  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  (Reminder, DateTime)? next;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final reminders = await reminderStore.list();
      if (mounted) {
        setState(() => next = nextReminder(reminders, DateTime.now()));
      }
    } on ApiException {
      // Same as no reminder: the card stays hidden.
    }
  }

  /// "Next Reminder", "Next Reminder · Tomorrow", "Next Reminder · Fri"
  static String _label(DateTime at, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final days = DateTime(at.year, at.month, at.day).difference(today).inDays;
    if (days == 0) {
      return 'Next Reminder';
    }
    if (days == 1) {
      return 'Next Reminder · Tomorrow';
    }
    return 'Next Reminder · ${_weekdays[at.weekday - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final found = next;
    if (found == null) {
      return const SizedBox.shrink();
    }
    final (reminder, at) = found;

    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context
              .findAncestorStateOfType<_DashboardScreenState>()
              ?._onNavigationSelected(3),
          child: Padding(
            padding: const EdgeInsets.all(17),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3DF),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(
                    Icons.notifications_active_rounded,
                    color: Color(0xFFF0A126),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _label(at, DateTime.now()),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF718096),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        reminder.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  reminder.timeText,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardMetricCard extends StatelessWidget {
  final IconData icon;
  final Color iconBackground;
  final Color iconColor;
  final String title;
  final String value;

  /// Colour of [value]; null = the normal text colour.
  final Color? valueColor;
  final String unit;
  final String footer;
  final Color footerColor;
  final VoidCallback onTap;
  const _DashboardMetricCard({
    required this.icon,
    required this.iconBackground,
    required this.iconColor,
    required this.title,
    required this.value,
    this.valueColor,
    required this.unit,
    required this.footer,
    required this.footerColor,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: iconBackground,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: iconColor, size: 21),
              ),
              const SizedBox(height: 11),
              Text(
                title,
                style: const TextStyle(fontSize: 12, color: Color(0xFF718096)),
              ),
              const SizedBox(height: 3),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      color: valueColor,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      unit,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF718096),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                footer,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: footerColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color background;
  final String title;
  final VoidCallback onTap;
  const _QuickActionCard({
    required this.icon,
    required this.iconColor,
    required this.background,
    required this.title,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 8),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: background,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: iconColor, size: 21),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentActivityCard extends StatelessWidget {
  final IconData icon;
  final Color iconBackground;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String value;

  /// Opens the full list of this kind; null = not tappable.
  final VoidCallback? onTap;
  const _RecentActivityCard({
    required this.icon,
    required this.iconBackground,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.value,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
        padding: const EdgeInsets.all(13),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: iconBackground,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(icon, color: iconColor, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF718096),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

/// The home screen's "Today" card: today's date and today's reminders from
/// the backend (GET /patients/{id}/reminders), earliest first.
class _TodayReminders extends StatefulWidget {
  const _TodayReminders();

  @override
  State<_TodayReminders> createState() => _TodayRemindersState();
}

class _TodayRemindersState extends State<_TodayReminders> {
  static const _weekdays = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  List<(Reminder, DateTime)>? today;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final reminders = await reminderStore.list();
      final now = DateTime.now();
      if (!mounted) {
        return;
      }
      setState(() {
        today = [
          for (final r in reminders)
            if (r.occurrenceOn(now) case final at?) (r, at),
        ]..sort((a, b) => a.$2.compareTo(b.$2));
      });
    } on ApiException {
      if (mounted) {
        setState(() => today = const []);
      }
    }
  }

  static Color _colorOf(String type) => switch (type) {
        Reminder.medication => const Color(0xFF765BD4),
        Reminder.meal => const Color(0xFFF0A126),
        Reminder.appointment => const Color(0xFF168AF7),
        Reminder.other => const Color(0xFF5F6E7D),
        _ => const Color(0xFFE95D76),
      };

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final list = today;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Today',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF32552A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_weekdays[now.weekday - 1]}, ${_months[now.month - 1]} ${now.day}',
                    style: const TextStyle(fontSize: 13, color: Color(0xFF587151)),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.70),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                list == null
                    ? '…'
                    : list.length == 1
                        ? '1 reminder'
                        : '${list.length} reminders',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF4F6848),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (list != null && list.isEmpty)
          const Text(
            'No reminders today. Add one from the Reminders tab.',
            style: TextStyle(fontSize: 12, color: Color(0xFF587151)),
          )
        else if (list != null)
          for (final (i, (reminder, _)) in list.take(4).indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            _ReminderMiniRow(
              time: reminder.timeText,
              title: reminder.title,
              activeColor: _colorOf(reminder.type),
            ),
          ],
      ],
    );
  }
}

class _ReminderMiniRow extends StatelessWidget {
  final String time;
  final String title;
  final Color activeColor;
  const _ReminderMiniRow({
    required this.time,
    required this.title,
    required this.activeColor,
  });
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 32,
            decoration: BoxDecoration(
              color: activeColor,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            time,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF42603B),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF496144),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddRecordSheet extends StatelessWidget {
  const _AddRecordSheet();
  void _open(BuildContext context, Widget screen) {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 26),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFD7E0E8),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Add Health Record',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            _BottomSheetRecordTile(
              icon: Icons.water_drop_rounded,
              background: const Color(0xFFFFEEF1),
              iconColor: const Color(0xFFE95D76),
              title: 'Blood Glucose',
              subtitle: 'Add a glucose measurement',
              onTap: () {
                _open(context, const GlucoseEntryScreen());
              },
            ),
            const SizedBox(height: 10),
            _BottomSheetRecordTile(
              icon: Icons.medication_rounded,
              background: const Color(0xFFF0ECFF),
              iconColor: const Color(0xFF765BD4),
              title: 'Insulin',
              subtitle: 'Add an insulin record',
              onTap: () {
                _open(context, const InsulinEntryScreen());
              },
            ),
            const SizedBox(height: 10),
            _BottomSheetRecordTile(
              icon: Icons.restaurant_rounded,
              background: const Color(0xFFFFF2E2),
              iconColor: const Color(0xFFF0A126),
              title: 'Meal',
              subtitle: 'Add a meal record',
              onTap: () {
                _open(context, const MealEntryScreen());
              },
            ),
            const SizedBox(height: 10),
            _BottomSheetRecordTile(
              icon: Icons.directions_run_rounded,
              background: const Color(0xFFEAF8EE),
              iconColor: const Color(0xFF35B779),
              title: 'Activity',
              subtitle: 'Add physical activity',
              onTap: () {
                _open(context, const ActivityEntryScreen());
              },
            ),
            const SizedBox(height: 10),
            _BottomSheetRecordTile(
              icon: Icons.biotech_rounded,
              background: labAccentLight,
              iconColor: labAccent,
              title: 'Lab Results',
              subtitle: 'Upload a lab report (photo or PDF)',
              onTap: () {
                _open(context, const LabResultsScreen());
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomSheetRecordTile extends StatelessWidget {
  final IconData icon;
  final Color background;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _BottomSheetRecordTile({
    required this.icon,
    required this.background,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: iconColor),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF718096),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF9AA8B7)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoreTab extends StatelessWidget {
  const _MoreTab();
  void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 30),
      children: [
        const Text(
          'More',
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Manage your DiaMate tools.',
          style: TextStyle(fontSize: 13, color: Color(0xFF718096)),
        ),
        const SizedBox(height: 20),
        _MoreTile(
          icon: Icons.group_add_outlined,
          title: 'Care Team',
          subtitle: 'Share your data with your doctor or family',
          onTap: () {
            _open(context, const CareTeamScreen());
          },
        ),
        _MoreTile(
          icon: Icons.medical_services_outlined,
          title: 'Doctor Notes',
          subtitle: 'Notes and recommendations from your doctor',
          onTap: () {
            _open(context, const DoctorNotesScreen());
          },
        ),
        _MoreTile(
          icon: Icons.restaurant_menu_rounded,
          title: 'Food Memory',
          subtitle: 'Your meals over 3 or 7 days and glucose around them',
          onTap: () {
            _open(context, const FoodMemoryScreen());
          },
        ),
        _MoreTile(
          icon: Icons.upload_file_rounded,
          title: 'Import CSV',
          subtitle: 'Import blood glucose data',
          onTap: () {
            _open(context, const CsvImportScreen());
          },
        ),
        _MoreTile(
          icon: Icons.cloud_off_rounded,
          title: 'Offline Mode',
          subtitle: 'Manage locally stored data',
          onTap: () {
            _open(context, const OfflineModeScreen());
          },
        ),
        _MoreTile(
          icon: Icons.picture_as_pdf_rounded,
          title: 'Health Report',
          subtitle: 'Export your records as PDF or CSV',
          onTap: () {
            _open(context, const PdfReportScreen());
          },
        ),
        _MoreTile(
          icon: Icons.logout_rounded,
          title: 'Log Out',
          subtitle: 'Sign out of your DiaMate account',
          onTap: () {
            _showLogoutDialog(context);
          },
        ),
      ],
    );
  }

  // -----------------------------------------------------------
  // LOGOUT
  // Same dialog as the doctor and caregiver dashboards.
  // -----------------------------------------------------------
  void _showLogoutDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(
            'Log out?',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          content: const Text('Are you sure you want to log out of DiaMate?'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
              },
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                // Deletes the stored token, then returns to the start screen.
                logoutAndReturnToStart(context);
              },
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFE85D75),
              ),
              child: const Text('Log Out'),
            ),
          ],
        );
      },
    );
  }
}

class _MoreTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _MoreTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 47,
                height: 47,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF5FF),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: const Color(0xFF168AF7)),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF718096),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF9AA8B7)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyAddTab extends StatelessWidget {
  const _EmptyAddTab();
  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}
