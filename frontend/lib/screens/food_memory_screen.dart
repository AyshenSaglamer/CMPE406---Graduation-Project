import 'package:flutter/material.dart';

import '../data/food_memory_store.dart';
import '../data/log_store.dart';
import '../data/meal_store.dart';
import '../services/api_exception.dart';
import '../utils/form_helpers.dart';

/// Smart Food Memory: what the AI service describes about the last 3 or 7
/// days of meals (nutrition, "What changed?", weekly summary, patterns) and,
/// for each meal, the glucose change observed around it.
///
/// Each part loads on its own, so one that has too little data (e.g. no meal
/// in the period before, for "What changed?") does not hide the others.
class FoodMemoryScreen extends StatefulWidget {
  const FoodMemoryScreen({
    super.key,
    this.patientId,
    this.patientName,
    this.showMealResponse = true,
    this.store,
    this.meals,
    this.initialPeriod = 7,
  });

  /// A followed patient (caregiver); null = the logged-in patient.
  final int? patientId;

  /// Shown under the title for [patientId].
  final String? patientName;

  /// The meal response needs the glucose permission too; a caregiver
  /// without it sees the meals but cannot open their response.
  final bool showMealResponse;

  /// Defaults to [foodMemoryStore] / [mealStore] (tests pass fakes).
  final FoodMemoryStore? store;
  final LogStore<MealRecord>? meals;

  /// 3 or 7.
  final int initialPeriod;

  @override
  State<FoodMemoryScreen> createState() => _FoodMemoryScreenState();
}

const _blue = Color(0xFF168AF7);
const _muted = Color(0xFF718096);
const _faint = Color(0xFF8A97A5);
const _orange = Color(0xFFF0A126);

class _FoodMemoryScreenState extends State<FoodMemoryScreen> {
  late int period = widget.initialPeriod;

  late Future<NutritionAnalysis> analysis;
  late Future<NutritionComparison> comparison;
  late Future<WeeklyNutritionSummary> weekly;
  late Future<NutritionPatterns> patterns;
  late Future<List<MealRecord>> meals;

  FoodMemoryStore get _store => widget.store ?? foodMemoryStore;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  void _loadAll() {
    final id = widget.patientId;
    analysis = _store.analysis(periodDays: period, patientId: id);
    comparison = _store.comparison(periodDays: period, patientId: id);
    weekly = _store.weekly(patientId: id);
    patterns = _store.patterns(periodDays: period, patientId: id);
    // The same calendar days as the analyses, today included.
    final now = DateTime.now();
    meals = (widget.meals ?? mealStore).fetch(
      from: DateTime(now.year, now.month, now.day - (period - 1)),
      patientId: id,
    );
  }

  Future<void> _refresh() async {
    setState(_loadAll);
    await Future.wait<Object?>([
      analysis.then<Object?>((v) => v, onError: (_) => null),
      meals.then<Object?>((v) => v, onError: (_) => null),
    ]);
  }

  void _choosePeriod(int days) {
    if (days == period) {
      return;
    }
    setState(() {
      period = days;
      _loadAll();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F9FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Food Memory',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            if (widget.patientName != null)
              Text(
                widget.patientName!,
                style: const TextStyle(fontSize: 12, color: _muted),
              ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          key: const Key('food-memory-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 32),
          children: [
            const Text(
              'What your logged meals show. Amounts from meal photos are '
              'estimates.',
              style: TextStyle(fontSize: 13, color: _muted, height: 1.4),
            ),
            const SizedBox(height: 12),
            SegmentedButton<int>(
              key: const Key('food-memory-period'),
              segments: [
                for (final days in FoodMemoryStore.periods)
                  ButtonSegment(value: days, label: Text('Last $days days')),
              ],
              selected: {period},
              showSelectedIcon: false,
              onSelectionChanged: (selection) => _choosePeriod(selection.first),
            ),
            const SizedBox(height: 16),
            _Section<NutritionAnalysis>(
              key: ValueKey('nutrition-$period'),
              title: 'Nutrition',
              icon: Icons.restaurant_menu_rounded,
              future: analysis,
              builder: (a) => _NutritionView(analysis: a),
            ),
            _Section<NutritionComparison>(
              key: ValueKey('comparison-$period'),
              title: 'What changed?',
              subtitle: 'Last $period days vs the $period days before',
              icon: Icons.compare_arrows_rounded,
              future: comparison,
              builder: (c) => _ComparisonView(comparison: c),
            ),
            _Section<WeeklyNutritionSummary>(
              key: const ValueKey('weekly'),
              title: 'Weekly summary',
              subtitle: 'Last 7 days',
              icon: Icons.calendar_view_week_rounded,
              future: weekly,
              builder: (w) => _Bullets(w.messages),
            ),
            _Section<NutritionPatterns>(
              key: ValueKey('patterns-$period'),
              title: 'Patterns',
              icon: Icons.insights_rounded,
              future: patterns,
              builder: (p) => _Bullets(p.observations),
            ),
            _Section<List<MealRecord>>(
              key: ValueKey('meals-$period'),
              title: 'Meals and glucose',
              subtitle: widget.showMealResponse
                  ? 'Tap a meal to see how glucose changed around it'
                  : null,
              icon: Icons.bloodtype_outlined,
              future: meals,
              builder: (list) => _MealList(
                meals: list,
                onOpen: widget.showMealResponse ? _openResponse : null,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Food Memory describes logged or estimated amounts only. It is '
              'not a diagnosis, does not say whether a change is good or bad '
              'and does not give treatment or insulin dose advice.',
              style: TextStyle(fontSize: 10.5, height: 1.4, color: _faint),
            ),
          ],
        ),
      ),
    );
  }

  void _openResponse(MealRecord meal) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => MealResponseSheet(
        meal: meal,
        future: _store.mealResponse(
          mealId: meal.id,
          patientId: widget.patientId,
        ),
      ),
    );
  }
}

/// What to show for a failed analysis.
String foodMemoryErrorMessage(Object error) {
  if (error is! ApiException) {
    return 'Something went wrong. Please try again.';
  }
  if (error.isNetworkError) {
    return 'No internet connection. Please try again.';
  }
  switch (error.statusCode) {
    case 400:
      // e.g. periodDays: "At least one meal is needed in the last 7 days".
      return error.fieldErrors.values.isNotEmpty
          ? error.fieldErrors.values.first
          : error.message;
    case 422:
      final detail = error.message.trim();
      return detail.isEmpty
          ? 'Not enough meal data for this yet.'
          : 'This could not be analysed: $detail';
    case 502:
    case 503:
      return 'The AI assistant is not available right now. '
          'Please try again later.';
    default:
      return error.message;
  }
}

class _Section<T> extends StatelessWidget {
  const _Section({
    super.key,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.future,
    required this.builder,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final Future<T> future;
  final Widget Function(T value) builder;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: _blue, size: 21),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
              ],
              const SizedBox(height: 12),
              FutureBuilder<T>(
                future: future,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Text(
                      foodMemoryErrorMessage(snapshot.error!),
                      style: const TextStyle(fontSize: 13, color: _muted),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  return builder(snapshot.data as T);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _amount(double value, String unit) =>
    '${formatNumber(double.parse(value.toStringAsFixed(1)))} $unit';

/// "14/12" from "2026-12-14".
String _day(String isoDate) {
  final date = DateTime.tryParse(isoDate);
  if (date == null) {
    return isoDate;
  }
  return '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}';
}

class _NutritionView extends StatelessWidget {
  const _NutritionView({required this.analysis});

  final NutritionAnalysis analysis;

  @override
  Widget build(BuildContext context) {
    final a = analysis;
    final maxCarbs = a.days.fold<double>(
      0,
      (m, d) => d.amounts.carbsG > m ? d.amounts.carbsG : m,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${a.mealCount} ${a.mealCount == 1 ? 'meal' : 'meals'}'
          '${a.startDate != null && a.endDate != null ? ' • ${_day(a.startDate!)} – ${_day(a.endDate!)}' : ''}',
          key: const Key('food-memory-meal-count'),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Text(
          switch (a.daysWithMeals) {
            null => 'Daily average',
            1 => 'On the 1 day with logged meals',
            final days => 'Average of the $days days with logged meals',
          },
          key: const Key('food-memory-average-label'),
          style: const TextStyle(fontSize: 12, color: _muted),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final n in Nutrient.all)
              Expanded(
                child: _AmountTile(
                  label: n.label,
                  value: _amount(n.of(a.dailyAverages), n.unit),
                ),
              ),
          ],
        ),
        if (a.days.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text(
            'Carbs per day',
            style: TextStyle(fontSize: 12, color: _muted),
          ),
          const SizedBox(height: 6),
          for (final day in a.days)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      _day(day.date),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: maxCarbs <= 0 ? 0 : day.amounts.carbsG / maxCarbs,
                        minHeight: 8,
                        color: _orange,
                        backgroundColor: const Color(0xFFF1F4F8),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      day.mealCount == 0
                          ? 'no meals'
                          : '${_amount(day.amounts.carbsG, 'g')} • '
                              '${day.amounts.caloriesKcal.round()} kcal',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 11, color: _muted),
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (a.incomplete) ...[
          const SizedBox(height: 8),
          const _IncompleteNote(),
        ],
      ],
    );
  }
}

class _AmountTile extends StatelessWidget {
  const _AmountTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F8FD),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 11, color: _muted)),
        ],
      ),
    );
  }
}

class _IncompleteNote extends StatelessWidget {
  const _IncompleteNote();

  @override
  Widget build(BuildContext context) {
    return const Text(
      'Some meals were saved without all amounts, so totals may be lower '
      'than what was eaten.',
      style: TextStyle(fontSize: 12, color: _muted, height: 1.4),
    );
  }
}

class _ComparisonView extends StatelessWidget {
  const _ComparisonView({required this.comparison});

  final NutritionComparison comparison;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (comparison.perLoggedDay)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Average per day with logged meals'
              '${comparison.previousDays != null && comparison.currentDays != null ? ' (${comparison.previousDays} → ${comparison.currentDays} days logged)' : ''}',
              key: const Key('food-memory-comparison-label'),
              style: const TextStyle(fontSize: 12, color: _muted),
            ),
          ),
        for (final n in Nutrient.all)
          if (comparison.changes[n.key] case final change?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(
                      n.label,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${_amount(change.previous, n.unit)} → '
                      '${_amount(change.current, n.unit)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  _ChangeChip(change: change),
                ],
              ),
            ),
        if (comparison.incomplete) const _IncompleteNote(),
      ],
    );
  }
}

/// Neutral colours on purpose: a change is not good or bad.
class _ChangeChip extends StatelessWidget {
  const _ChangeChip({required this.change});

  final NutrientChange change;

  @override
  Widget build(BuildContext context) {
    final icon = change.increased
        ? Icons.arrow_upward_rounded
        : change.decreased
            ? Icons.arrow_downward_rounded
            : Icons.remove_rounded;
    final percent = change.percentageChange;
    final text = percent == null
        ? (change.increased ? 'new' : '–')
        : '${percent.abs().round()}%';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF4FA),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF4A5B6E)),
          const SizedBox(width: 2),
          Text(
            text,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _Bullets extends StatelessWidget {
  const _Bullets(this.items);

  final List<String> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Text(
        'Nothing to note for this period.',
        style: TextStyle(fontSize: 13, color: _muted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 5),
                  child: Icon(Icons.circle, size: 6, color: _blue),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    item,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MealList extends StatelessWidget {
  const _MealList({required this.meals, this.onOpen});

  final List<MealRecord> meals;
  final void Function(MealRecord meal)? onOpen;

  @override
  Widget build(BuildContext context) {
    if (meals.isEmpty) {
      return const Text(
        'No meals logged in this period.',
        style: TextStyle(fontSize: 13, color: _muted),
      );
    }
    return Column(
      children: [
        for (final meal in meals)
          ListTile(
            key: ValueKey('food-memory-meal-${meal.id}'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const CircleAvatar(
              radius: 18,
              backgroundColor: Color(0xFFFFF2E2),
              child: Icon(Icons.restaurant_rounded, color: _orange, size: 18),
            ),
            title: Text(
              meal.description?.trim().isNotEmpty == true
                  ? meal.description!.trim()
                  : meal.mealType,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                '${meal.mealType} • ${formatRelativeDay(meal.eatenAt)}',
                if (meal.carbsG != null) _amount(meal.carbsG!, 'g carbs'),
                if (meal.caloriesKcal != null)
                  '${meal.caloriesKcal!.round()} kcal',
              ].join(' • '),
              maxLines: 2,
            ),
            trailing: onOpen == null
                ? null
                : const Icon(Icons.chevron_right_rounded, color: _faint),
            onTap: onOpen == null ? null : () => onOpen!(meal),
          ),
      ],
    );
  }
}

/// The glucose change observed around one meal.
class MealResponseSheet extends StatelessWidget {
  const MealResponseSheet({
    super.key,
    required this.meal,
    required this.future,
  });

  final MealRecord meal;
  final Future<MealResponse> future;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Glucose around this meal',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              '${meal.description?.trim().isNotEmpty == true ? meal.description!.trim() : meal.mealType}'
              ' • ${formatRelativeDay(meal.eatenAt)}',
              style: const TextStyle(fontSize: 13, color: _muted),
            ),
            const SizedBox(height: 16),
            FutureBuilder<MealResponse>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(
                    foodMemoryErrorMessage(snapshot.error!),
                    style: const TextStyle(fontSize: 13, color: _muted),
                  );
                }
                final response = snapshot.data;
                if (response == null) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return _ResponseView(response: response);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ResponseView extends StatelessWidget {
  const _ResponseView({required this.response});

  final MealResponse response;

  @override
  Widget build(BuildContext context) {
    final r = response;
    if (!r.hasResult) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            r.message ??
                'Suitable glucose readings were not found around this meal.',
            key: const Key('meal-response-not-enough'),
            style: const TextStyle(fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 8),
          const Text(
            'To see it next time, measure glucose up to an hour before the '
            'meal and about two hours after it.',
            style: TextStyle(fontSize: 12, color: _muted, height: 1.4),
          ),
        ],
      );
    }

    final change = r.changeMgDl ?? (r.after!.valueMgDl - r.before!.valueMgDl);
    final sign = change > 0 ? '+' : '';
    final minutes = r.after!.minutesAfterMeal;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _Reading(
                label: 'Before',
                reading: r.before!,
              ),
            ),
            const Icon(Icons.arrow_forward_rounded, color: _faint),
            Expanded(
              child: _Reading(
                label: minutes == null
                    ? 'After'
                    : 'After ${minutes.round()} min',
                reading: r.after!,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Observed change: $sign${formatNumber(change)} mg/dL',
          key: const Key('meal-response-change'),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        if (r.disclaimer != null) ...[
          const SizedBox(height: 10),
          Text(
            r.disclaimer!,
            style: const TextStyle(fontSize: 10.5, height: 1.4, color: _faint),
          ),
        ],
      ],
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({required this.label, required this.reading});

  final String label;
  final ResponseReading reading;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 4),
        Text(
          '${formatNumber(reading.valueMgDl)} mg/dL',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        if (reading.time != null)
          Text(
            formatClock(reading.time!),
            style: const TextStyle(fontSize: 12, color: _muted),
          ),
      ],
    );
  }
}
