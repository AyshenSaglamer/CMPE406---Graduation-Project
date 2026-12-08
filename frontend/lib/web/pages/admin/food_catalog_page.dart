import 'package:flutter/material.dart';

import '../../../data/admin_store.dart';
import '../../../services/api_exception.dart';
import '../../../theme/app_theme.dart';
import '../../widgets/panel_card.dart';
import 'admin_widgets.dart';

/// Which foods are listed.
enum FoodFilter {
  all('All', null),
  onlyVerified('Verified', true),
  onlyUnverified('Not verified', false);

  const FoodFilter(this.label, this.verified);

  final String label;
  final bool? verified;
}

/// "12.5", "12", or "—".
String formatAmount(double? value) {
  if (value == null) return '—';
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(1);
}

/// Admin: the foods the meal log and the photo model use, per 100 g. Add and
/// edit foods, and mark their values verified.
class FoodCatalogPage extends StatefulWidget {
  const FoodCatalogPage({super.key, this.store});

  final AdminStore? store;

  @override
  State<FoodCatalogPage> createState() => _FoodCatalogPageState();
}

class _FoodCatalogPageState extends State<FoodCatalogPage> {
  final search = TextEditingController();
  FoodFilter filter = FoodFilter.all;
  AdminPage<AdminFood>? result;
  bool loading = true;
  String? error;
  final busy = <int>{};
  int _request = 0;

  AdminStore get store => widget.store ?? adminStore;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load({int page = 0}) async {
    final request = ++_request;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await store.foods(
          q: search.text, verified: filter.verified, page: page);
      if (!mounted || request != _request) return;
      setState(() => result = next);
    } on ApiException catch (e) {
      if (!mounted || request != _request) return;
      setState(() => error = e.message);
    } finally {
      if (mounted && request == _request) setState(() => loading = false);
    }
  }

  void replace(AdminFood food) =>
      setState(() => result = result?.replacing(food, (f) => f.id));

  Future<void> add() async {
    final food = await showDialog<AdminFood>(
      context: context,
      builder: (_) => FoodDialog(store: store),
    );
    if (food == null || !mounted) return;
    showPanelMessage(context, '${food.displayName} added. Verify its values '
        'when they are checked.');
    load();
  }

  Future<void> edit(AdminFood food) async {
    final updated = await showDialog<AdminFood>(
      context: context,
      builder: (_) => FoodDialog(store: store, food: food),
    );
    if (updated == null || !mounted) return;
    replace(updated);
    if (food.verified && !updated.verified) {
      showPanelMessage(context, 'Values changed, so ${updated.displayName} '
          'is no longer verified.');
    }
  }

  Future<void> setVerified(AdminFood food, bool verified) async {
    setState(() => busy.add(food.id));
    try {
      replace(await store.setFoodVerified(food.id, verified));
    } on ApiException catch (e) {
      if (mounted) showPanelMessage(context, e.message);
    } finally {
      if (mounted) setState(() => busy.remove(food.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            PanelSearchField(
              controller: search,
              hint: 'Search foods',
              onSubmitted: (_) => load(),
            ),
            SegmentedButton<FoodFilter>(
              showSelectedIcon: false,
              segments: [
                for (final f in FoodFilter.values)
                  ButtonSegment(value: f, label: Text(f.label)),
              ],
              selected: {filter},
              onSelectionChanged: (selection) {
                setState(() => filter = selection.first);
                load();
              },
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: loading ? null : () => load(page: current?.page ?? 0),
              icon: const Icon(Icons.refresh_rounded),
            ),
            FilledButton.icon(
              onPressed: add,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add food'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        PanelCard(
          title: 'Foods (values per 100 g)',
          trailing: current == null || current.totalElements == 0
              ? null
              : Text(
                  '${current.totalElements} food'
                  '${current.totalElements == 1 ? '' : 's'}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: DiaMateTheme.textSecondary,
                  ),
                ),
          child: LoadState(
            loading: loading,
            error: error,
            empty: current == null || current.items.isEmpty,
            emptyText: search.text.trim().isEmpty && filter == FoodFilter.all
                ? 'The catalog is empty.'
                : 'No food matches these filters.',
            onRetry: load,
            child: current == null
                ? const SizedBox.shrink()
                : Column(
                    children: [
                      _header(),
                      for (final food in current.items) _row(food),
                      Pager(page: current, onPage: (p) => load(page: p)),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _header() {
    return const Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(flex: 4, child: HeaderText('FOOD')),
          Expanded(flex: 2, child: HeaderText('KCAL')),
          Expanded(flex: 2, child: HeaderText('CARBS (G)')),
          Expanded(flex: 2, child: HeaderText('PROTEIN (G)')),
          Expanded(flex: 2, child: HeaderText('FAT (G)')),
          Expanded(flex: 2, child: HeaderText('SERVING (G)')),
          Expanded(flex: 3, child: HeaderText('SOURCE')),
          SizedBox(width: 110, child: HeaderText('STATUS')),
          SizedBox(width: 220),
        ],
      ),
    );
  }

  Widget _row(AdminFood food) {
    return TableRowBox(
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(food.displayName,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                MutedText(food.name),
              ],
            ),
          ),
          Expanded(flex: 2, child: Text(formatAmount(food.kcalPer100g))),
          Expanded(flex: 2, child: Text(formatAmount(food.carbsGPer100g))),
          Expanded(flex: 2, child: Text(formatAmount(food.proteinGPer100g))),
          Expanded(flex: 2, child: Text(formatAmount(food.fatGPer100g))),
          Expanded(flex: 2, child: Text(formatAmount(food.defaultServingG))),
          Expanded(
            flex: 3,
            // Sources can be long (rough_estimate_general_knowledge_...): one
            // line, the full name on hover.
            child: Tooltip(
              message: food.nutritionSource ?? '',
              child: Text(
                food.nutritionSource ?? '—',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 13, color: DiaMateTheme.textSecondary),
              ),
            ),
          ),
          SizedBox(
            width: 110,
            child: Align(
              alignment: Alignment.centerLeft,
              child: food.verified
                  ? const StatusChip('Verified', color: DiaMateTheme.success)
                  : const StatusChip('Not verified',
                      color: DiaMateTheme.warning),
            ),
          ),
          SizedBox(
            width: 220,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => edit(food),
                  child: const Text('Edit'),
                ),
                if (busy.contains(food.id))
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (food.verified)
                  TextButton(
                    onPressed: () => setVerified(food, false),
                    child: const Text('Unverify'),
                  )
                else
                  Tooltip(
                    message: food.canBeVerified
                        ? ''
                        : 'Add calories and carbs first',
                    child: TextButton(
                      onPressed: food.canBeVerified
                          ? () => setVerified(food, true)
                          : null,
                      child: const Text('Verify'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Add a food (no [food]) or edit one. Pops with the saved food.
class FoodDialog extends StatefulWidget {
  const FoodDialog({super.key, required this.store, this.food});

  final AdminStore store;
  final AdminFood? food;

  @override
  State<FoodDialog> createState() => _FoodDialogState();
}

class _FoodDialogState extends State<FoodDialog> {
  final formKey = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.food?.name);
  late final displayName =
      TextEditingController(text: widget.food?.displayName);
  late final kcal = TextEditingController(
      text: _text(widget.food?.kcalPer100g));
  late final carbs = TextEditingController(
      text: _text(widget.food?.carbsGPer100g));
  late final protein = TextEditingController(
      text: _text(widget.food?.proteinGPer100g));
  late final fat = TextEditingController(
      text: _text(widget.food?.fatGPer100g));
  late final serving = TextEditingController(
      text: _text(widget.food?.defaultServingG));
  late final source =
      TextEditingController(text: widget.food?.nutritionSource);
  bool saving = false;
  Map<String, String> fieldErrors = const {};
  String? error;

  bool get editing => widget.food != null;

  static String _text(double? v) => v == null ? '' : formatAmount(v);

  @override
  void dispose() {
    for (final c in [name, displayName, kcal, carbs, protein, fat, serving, source]) {
      c.dispose();
    }
    super.dispose();
  }

  static double? _number(String text) =>
      text.trim().isEmpty ? null : double.tryParse(text.trim().replaceAll(',', '.'));

  /// Empty is allowed (values may come later); otherwise a number in range.
  static String? Function(String?) _range(String label, double min, double max) {
    return (value) {
      if (value == null || value.trim().isEmpty) return null;
      final n = _number(value);
      if (n == null) return '$label must be a number';
      if (n < min || n > max) return '$label must be $min–$max';
      return null;
    };
  }

  Future<void> save() async {
    setState(() {
      fieldErrors = const {};
      error = null;
    });
    if (!formKey.currentState!.validate()) return;
    final draft = FoodDraft(
      displayName: displayName.text.trim(),
      kcalPer100g: _number(kcal.text),
      carbsGPer100g: _number(carbs.text),
      proteinGPer100g: _number(protein.text),
      fatGPer100g: _number(fat.text),
      defaultServingG: _number(serving.text),
      nutritionSource: source.text.trim().isEmpty ? null : source.text.trim(),
    );
    setState(() => saving = true);
    try {
      final saved = editing
          ? await widget.store.updateFood(widget.food!.id, draft)
          : await widget.store.createFood(name.text, draft);
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        fieldErrors = e.fieldErrors;
        error = e.fieldErrors.isEmpty ? e.message : null;
      });
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget field(
    TextEditingController controller,
    String label,
    String key, {
    String? Function(String?)? validator,
    bool enabled = true,
    String? helper,
    bool number = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        enabled: enabled && !saving,
        validator: validator,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : null,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 2,
          errorText: fieldErrors[key],
          errorMaxLines: 3,
          isDense: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(editing ? 'Edit ${widget.food!.displayName}' : 'Add a food'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field(
                  name,
                  'Machine name',
                  'name',
                  enabled: !editing,
                  helper: editing
                      ? 'Cannot be changed.'
                      : 'The name the photo model uses, e.g. apple_pie. '
                          'Cannot be changed later.',
                  validator: editing
                      ? null
                      : (v) {
                          final t = v?.trim() ?? '';
                          if (t.isEmpty) return 'Machine name is required';
                          if (!RegExp(r'^[a-z0-9_]{1,100}$').hasMatch(t)) {
                            return 'Only lower-case letters, digits and _';
                          }
                          return null;
                        },
                ),
                field(displayName, 'Display name', 'displayName',
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Display name is required'
                        : null),
                field(kcal, 'Calories per 100 g', 'kcalPer100g',
                    number: true, validator: _range('Calories', 0, 900)),
                field(carbs, 'Carbs per 100 g (g)', 'carbsGPer100g',
                    number: true, validator: _range('Carbs', 0, 100)),
                field(protein, 'Protein per 100 g (g)', 'proteinGPer100g',
                    number: true, validator: _range('Protein', 0, 100)),
                field(fat, 'Fat per 100 g (g)', 'fatGPer100g',
                    number: true, validator: _range('Fat', 0, 100)),
                field(serving, 'Default serving (g)', 'defaultServingG',
                    number: true, validator: _range('Serving', 1, 5000)),
                field(source, 'Nutrition source', 'nutritionSource',
                    helper: 'Where the values come from. Empty means "admin".'),
                if (editing && widget.food!.verified)
                  const MutedText('Changing calories, carbs, protein, fat or '
                      'the serving clears "verified".'),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error!,
                        style: const TextStyle(color: DiaMateTheme.danger)),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(editing ? 'Save' : 'Add food'),
        ),
      ],
    );
  }
}
