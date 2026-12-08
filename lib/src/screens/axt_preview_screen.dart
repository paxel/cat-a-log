import 'package:catalog_core/catalog_core.dart';
import 'package:material_ui/material_ui.dart';

import '../field_labels.dart';
import '../l10n.dart';
import '../layout.dart';

/// What a received AXT file brings, before anything is taken (cat-1039):
/// the app and its key, a first contact, and the records with the
/// matches suggested for them, which the keeper changes with a tap.
/// Pops true to take the file, nothing to leave it.
class AxtPreviewScreen extends StatefulWidget {
  final CatalogStore store;
  final ReceivePlan plan;

  const AxtPreviewScreen({super.key, required this.store, required this.plan});

  @override
  State<AxtPreviewScreen> createState() => _AxtPreviewScreenState();
}

class _AxtPreviewScreenState extends State<AxtPreviewScreen> {
  ReceivePlan get plan => widget.plan;
  CatalogStore get store => widget.store;

  Future<T?> _menuAt<T>(Offset at, List<(T, String)> items) => showMenu<T>(
    context: context,
    position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
    items: [
      for (final (value, label) in items)
        PopupMenuItem(value: value, child: Text(label)),
    ],
  );

  String _catName(String id) =>
      store.current(id, Keys.name) ?? context.t.unnamed;

  /// A menu entry needs a value even for "none": this one stands for it.
  static const _none = '';

  Future<void> _choosePet(ReceivedRecord r, Offset at) async {
    final t = context.t;
    final chosen = await _menuAt<String>(at, [
      (_none, t.newCat),
      for (final c in store.cats()) (c.id, c.name),
    ]);
    if (chosen == null) return;
    setState(() => plan.petChoice[r.id] = chosen == _none ? null : chosen);
  }

  Future<void> _chooseClowder(ReceivedRecord r, Offset at) async {
    final t = context.t;
    final chosen = await _menuAt<String>(at, [
      (_none, t.newClowder),
      for (final c in store.clowders()) (c.id, c.name),
    ]);
    if (chosen == null) return;
    setState(() => plan.placeChoice[r.id] = chosen == _none ? null : chosen);
  }

  Future<void> _chooseCat(ReceivedRecord r, Offset at) async {
    final t = context.t;
    final chosen = await _menuAt<String>(at, [
      (_none, t.axtLeaveOut),
      for (final c in store.cats()) (c.id, c.name),
    ]);
    if (chosen == null) return;
    setState(() => plan.assignChoice[r.id] = chosen == _none ? null : chosen);
  }

  Future<void> _chooseField(ReceivedRecord r, Dimension d, Offset at) async {
    final t = context.t;
    final quantity = r.value?['quantity'] as String? ?? '';
    final chosen = await _menuAt<String>(at, [
      for (final def in store.fieldDefs(scope: FieldScope.cat))
        if (def.type == FieldType.unitValue && def.unitDimension == d)
          (def.id, fieldDefName(t, def)),
      (newFieldChoice, t.axtNewField(quantity)),
      (_none, t.axtLeaveOut),
    ]);
    if (chosen == null) return;
    setState(() => plan.fieldChoice[r.id] = chosen == _none ? null : chosen);
  }

  String _fieldText(ReceivedRecord r) {
    final t = context.t;
    final choice = plan.fieldChoice[r.id];
    if (choice == null) return t.axtLeaveOut;
    if (choice == newFieldChoice) {
      return t.axtNewField(r.value?['quantity'] as String? ?? '');
    }
    for (final def in store.fieldDefs()) {
      if (def.id == choice) return fieldDefName(t, def);
    }
    return t.axtLeaveOut;
  }

  Future<void> _block() async {
    final t = context.t;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.blockAppTitle(plan.appName)),
        content: Text(t.blockAppBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t.blockApp),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    store.blockApp(plan.preview.sender, plan.appName);
    Navigator.of(context).pop();
  }

  Widget _row({
    required IconData icon,
    required String title,
    String? subtitle,
    void Function(Offset at)? choose,
  }) => Builder(
    builder: (row) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: choose == null ? null : const Icon(Icons.arrow_drop_down),
      // The menu drops down from the row it belongs to.
      onTap: choose == null
          ? null
          : () {
              final box = row.findRenderObject();
              if (box is! RenderBox) return;
              choose(box.localToGlobal(Offset(0, box.size.height)));
            },
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );

  List<Widget> _assigned(ReceivedRecord r) => [
    if (plan.assignChoice.containsKey(r.id))
      _row(
        icon: Icons.subdirectory_arrow_right,
        title: switch (plan.assignChoice[r.id]) {
          final String cat => _catName(cat),
          null => context.t.axtLeaveOut,
        },
        subtitle: context.t.axtChooseCat,
        choose: (at) => _chooseCat(r, at),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final there = [
      for (final r in plan.records)
        if (!r.withdrawn) r,
    ];
    final removed = plan.records.length - there.length;
    List<ReceivedRecord> of(String type) => [
      for (final r in there)
        if (r.type == type) r,
    ];
    final pets = of(AxtTypes.pet);
    final places = of(AxtTypes.place);
    final values = of(AxtTypes.measurement);
    final appointments = of(AxtTypes.appointment);
    final tasks = of(AxtTypes.task);
    final photos = of(AxtTypes.document);
    final first = plan.preview.firstContact;
    return Scaffold(
      appBar: pageBar(
        context,
        title: Text(t.axtFromApp(plan.appName)),
        actions: [
          PageAction.labelled(
            label: first ? t.axtAcceptAndTake : t.axtTake,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            leading: const Icon(Icons.key),
            title: Text(plan.appName),
            subtitle: Text(t.axtKeyLine(plan.preview.shortFingerprint)),
          ),
          if (first)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(t.axtFirstContact),
            ),
          if (pets.isNotEmpty) _heading(t.cats),
          for (final r in pets)
            _row(
              icon: Icons.pets,
              title: r.value?['name'] as String? ?? t.unnamed,
              subtitle: switch (plan.petChoice[r.id]) {
                final String cat => t.axtUpdates(_catName(cat)),
                null => t.newCat,
              },
              choose: (at) => _choosePet(r, at),
            ),
          if (places.isNotEmpty) _heading(t.clowders),
          for (final r in places)
            _row(
              icon: Icons.home_outlined,
              title: r.value?['name'] as String? ?? t.unnamed,
              subtitle: switch (plan.placeChoice[r.id]) {
                final String clowder => t.axtUpdates(
                  store.current(clowder, Keys.name) ?? t.unnamed,
                ),
                null => t.newClowder,
              },
              choose: (at) => _chooseClowder(r, at),
            ),
          if (values.isNotEmpty) _heading(t.shareKindMeasurements),
          for (final r in values) ...[
            switch (receivedUnitDimension(r.value?['unit'])) {
              final Dimension d => _row(
                icon: Icons.straighten,
                title:
                    '${r.value?['quantity'] ?? ''}: '
                    '${r.value?['value'] ?? ''} ${r.value?['unit'] ?? ''}',
                subtitle: _fieldText(r),
                choose: (at) => _chooseField(r, d, at),
              ),
              null => _row(
                icon: Icons.straighten,
                title: '${r.value?['quantity'] ?? ''}',
                subtitle: t.axtUnitUnknown('${r.value?['unit'] ?? ''}'),
              ),
            },
            ..._assigned(r),
          ],
          if (appointments.isNotEmpty) _heading(t.shareKindAppointments),
          for (final r in appointments) ...[
            _row(icon: Icons.event, title: r.value?['title'] as String? ?? ''),
            ..._assigned(r),
          ],
          if (tasks.isNotEmpty) _heading(t.shareKindChores),
          for (final r in tasks) ...[
            _row(
              icon: Icons.task_alt,
              title: r.value?['title'] as String? ?? '',
            ),
            ..._assigned(r),
          ],
          if (photos.isNotEmpty) _heading(t.photos),
          for (final r in photos) ...[
            _row(
              icon: Icons.photo_outlined,
              title: r.value?['title'] as String? ?? '',
            ),
            ..._assigned(r),
          ],
          if (removed > 0)
            _row(
              icon: Icons.remove_circle_outline,
              title: t.axtRemovedByApp(removed),
            ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: _block,
              icon: const Icon(Icons.block),
              label: Text(t.blockApp),
            ),
          ),
        ],
      ),
    );
  }
}
