import 'dart:async';

import 'dart:typed_data';

import 'package:catalog_core/catalog_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../move_dialog.dart';
import '../move_to_catalog.dart';
import '../layout.dart';
import '../celebration.dart';
import '../field_editing.dart';
import '../registry_lookup.dart';
import '../flier_capture.dart';
import '../image_import.dart';
import '../hidden.dart';
import '../image_provider_cache.dart';
import '../plausibility.dart';
import '../share_publicly.dart';
import 'app_shares_screen.dart';
import '../l10n.dart';
import '../merge_dialogs.dart';
import '../new_field_dialog.dart';
import '../spotlight.dart';
import '../stray_cam.dart';
import '../widgets/cat_avatar.dart';
import '../widgets/missing_photo.dart';
import '../reminders/mirror_hook.dart';
import '../reminders/done_today.dart';
import '../reminders/appointment_dialog.dart';
import '../reminders/reminder_dialog.dart';
import '../chores/chore_dialog.dart';
import '../widgets/add_fan.dart';
import '../reminders/plan_entity.dart';
import '../widgets/cat_ear.dart';
import '../widgets/field_list.dart';
import '../widgets/appointment_card.dart';
import '../widgets/reminder_card.dart';
import 'card_screen.dart';
import 'conflicts_screen.dart';
import 'photo_edit_screen.dart';
import 'map_screen.dart';
import 'photo_viewer_screen.dart';
import 'timeline_screen.dart';
import 'missing_poster_screen.dart';
import 'vet_report_screen.dart';
import 'field_graph_screen.dart';
import 'field_history_screen.dart';
import '../widgets/chore_row.dart';
import '../chores/chore_feedback.dart';
import '../widgets/fold_section.dart';
import '../chores/chore_reminders.dart';

/// One Cat: membership, Fields, photo gallery, timeline access.
class CatDetailScreen extends StatefulWidget {
  final CatalogStore store;
  final String catId;

  /// Fresh cats open in edit mode: they exist to be filled in (#46).
  final bool startEditing;

  const CatDetailScreen({
    super.key,
    required this.store,
    required this.catId,
    this.startEditing = false,
  });

  @override
  State<CatDetailScreen> createState() => _CatDetailScreenState();
}

// Sentinel for "no clowder" in the move dialog, where null means canceled.

class _CatDetailScreenState extends State<CatDetailScreen> {
  CatalogStore get store => widget.store;
  String get id => widget.catId;

  /// Read-only until the pencil is pressed (#46); every visit starts
  /// calm — except a freshly created cat, which opens ready to fill in.
  late bool _editing = widget.startEditing;

  @override
  void initState() {
    super.initState();
    // The agenda's plans start with the page looked at last.
    rememberViewed(store, id);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => runSpotlights(context, store, 'cat'),
    );
  }

  Future<void> _rename() async {
    final current = store.current(id, Keys.name) ?? '';
    final name = await _askForText(context, context.t.renameCat, current);
    if (name == null || name.isEmpty || name == current) return;
    store.append(id, Keys.name, name);
    if (!mounted) return;
    setState(() {});
  }

  /// Frames from a video landing one by one: (done, total) while it
  /// runs, null otherwise.
  (int, int)? _adding;

  /// A photo from the camera or the gallery. Refresh unconditionally:
  /// even a canceled or half-failed add must leave the grid showing
  /// exactly what the store holds.
  Future<void> _addPhotoFrom(ImageSource source) async {
    await addPhotoFrom(context, store, id, source);
    if (mounted) setState(() {});
  }

  Future<void> _addFromVideo() async {
    await addPhotosFromVideo(
      context,
      store,
      id,
      onProgress: (done, total) {
        if (!mounted) return;
        setState(() => _adding = done < total ? (done, total) : null);
      },
    );
    if (mounted) setState(() => _adding = null);
  }

  /// One dialog: the homes and "stray", a tap moves at once; the date
  /// row at the foot is for the rare historic move, today otherwise.
  Future<void> _move() async {
    final currentClowder = store.current(id, Keys.clowder);
    final picked = await showDialog<(String?, DateTime)>(
      context: context,
      builder: (context) =>
          MoveDialog(clowders: store.clowders(), current: currentClowder),
    );
    if (picked == null || !mounted) return; // dialog dismissed
    final (destination, asOf) = picked;
    if (destination == currentClowder) return;
    store.moveCat(id, destination, date: asOf);
    setState(() {});
    maybeCelebrateAdoption(context, store, destination);
  }

  Future<void> _editField(FieldDef def) async {
    final edit = await editFieldValue(
      context,
      def,
      store.current(id, def.key),
      store: store,
      excludeId: id,
    );
    if (edit == null || !mounted) return;
    final objection = starterFieldObjection(store, id, def, edit.value);
    if (objection != null) {
      await explainObjection(context, objection);
      return;
    }
    store.append(id, def.key, edit.value, date: edit.date);
    if (def.slug == 'breed') store.learnBreed(id, edit.value);
    if (edit.private != store.isFieldPrivate(id, def.key)) {
      store.setFieldPrivate(id, def.key, edit.private);
    }
    if (!mounted) return;
    setState(() {});
  }

  void _showOnMap(FieldDef def, String value) {
    final pos = CatalogStore.parsePosition(value);
    if (pos == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MapScreen(
          store: store,
          initialCenter: LatLng(pos.$1, pos.$2),
          // The spot the page asked for gets a pin, whatever the map's
          // own rules say (#88) — and its trail, once there is one.
          focus: (id, LatLng(pos.$1, pos.$2)),
          trailOf: hasValueHistory(store, id, def.key) ? (id, def.key) : null,
        ),
      ),
    );
  }

  /// The three kinds of plan, each straight into its editor with this
  /// cat as the For field.
  Future<void> _addAppointment() async {
    final saved = await showAppointmentDialog(context, store, entityId: id);
    if (saved != null && mounted) _plansChanged();
  }

  Future<void> _addReminder() async {
    if (await showAddReminder(context, store, entityId: id) && mounted) {
      _plansChanged();
    }
  }

  Future<void> _addChore() async {
    final saved = await showChoreDialog(context, store, entityId: id);
    if (saved != null && mounted) _plansChanged();
  }

  Future<void> _openEntity(String entityId) async {
    if (entityId == id) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CatDetailScreen(store: store, catId: entityId),
      ),
    );
    if (mounted) setState(() {});
  }

  void _plansChanged() {
    // A tick here earns the same cheer as one on the agenda.
    afterChoreTick(context, store, manager: catalogManager);
    setState(() {});
    mirrorAfterChange(context, store);
    unawaited(
      refreshChoreReminders(
        store,
        body: (c) => store.current(c.entity, Keys.name) ?? context.t.unnamed,
      ),
    );
  }

  /// The cat's live plans, as the agenda shows them — nothing vanishes
  /// into the agenda alone, and a field without a fact can carry one.
  List<Widget> _plannedSection() {
    // Live plans, and the ones ticked today still in their place.
    final mine = store.resolveEntity(id);
    final plans = [
      for (final r in store.activeReminders())
        if (r.entity == mine) r,
      for (final r in doneRemindersToday(store))
        if (r.entity == mine) r,
    ];
    final appointments = [
      ...store.appointmentsOf(id),
      for (final a in doneAppointmentsToday(store))
        if (store.resolveEntity(a.entity) == mine) a,
    ];
    final chores = partitionChores(
      store,
      store.choresOf(id),
      DateUtils.dateOnly(clockNow()),
    );
    final laterCount = chores.later.length + chores.paused.length;
    if (plans.isEmpty &&
        appointments.isEmpty &&
        chores.due.isEmpty &&
        laterCount == 0) {
      return const [];
    }
    final today = DateUtils.dateOnly(clockNow());
    return [
      const Divider(),
      Spotlight(
        id: 'cat-chores',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            context.t.plannedSection,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      // Its chores: today's occurrence while the chore is due today,
      // ticked or not — a tick must not turn the row into tomorrow's;
      // otherwise the next due day.
      // Its chores due today, ticked or not; the rest, and the paused
      // ones, wait behind a fold like the agenda's Coming up.
      for (final c in chores.due)
        ChoreRow(
          store: store,
          chore: c,
          due: today,
          today: today,
          showEntity: false,
          onChanged: _plansChanged,
        ),
      if (laterCount > 0)
        FoldSection(
          store: store,
          id: 'page-upcoming',
          title: context.t.upcomingSection,
          count: laterCount,
          children: [
            for (final c in chores.later)
              ChoreRow(
                store: store,
                chore: c,
                due: nextDue(c, store.choreTicks(c), today) ?? today,
                today: today,
                showEntity: false,
                onChanged: _plansChanged,
              ),
            for (final c in chores.paused)
              ChoreRow(
                store: store,
                chore: c,
                due: today,
                today: today,
                showEntity: false,
                onChanged: _plansChanged,
              ),
          ],
        ),
      // A vet run shows its other cats as chips; delete here takes only
      // this entity out of it.
      for (final a in appointments)
        AppointmentCard(
          store: store,
          appointment: a,
          members: store.groupOf(a),
          showEntity: false,
          onChanged: _plansChanged,
          onOpenEntity: _openEntity,
        ),
      for (final r in plans)
        ReminderCard(
          store: store,
          reminder: r,
          showEntity: false,
          onChanged: _plansChanged,
        ),
    ];
  }

  Future<void> _openTimeline({String? field}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TimelineScreen(store: store, entityId: id, field: field),
      ),
    );
    // Reverts happen on the timeline — the page must show them.
    if (mounted) setState(() {});
  }

  /// The menu behind a photo, at the finger: profile, crop, mark,
  /// delete.
  Future<void> _imageMenu(String hash, Offset at) async {
    final t = context.t;
    final isProfile = store.profileImage(id) == hash;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        PopupMenuItem(
          value: 'profile',
          enabled: !isProfile,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.star),
            title: Text(isProfile ? t.thisIsProfileImage : t.setAsProfileImage),
          ),
        ),
        PopupMenuItem(
          value: 'crop',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.crop),
            title: Text(t.cropPhoto),
          ),
        ),
        PopupMenuItem(
          value: 'mark',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.circle_outlined),
            title: Text(t.markPhoto),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.delete_outline),
            title: Text(t.deletePhoto),
          ),
        ),
      ],
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'profile':
        store.setProfileImage(id, hash);
        setState(() {});
      case 'crop':
        await _editPhoto(hash, PhotoEditMode.crop);
      case 'mark':
        await _editPhoto(hash, PhotoEditMode.mark);
      case 'delete':
        final sure = await _confirm(
          context,
          t.deletePhotoTitle,
          t.deletePhotoBody,
        );
        if (sure && mounted) {
          store.deleteImage(id, hash);
          setState(() {});
        }
    }
  }

  /// Crop or mark an existing photo: the edited copy joins as a NEW
  /// photo; the original stays (one litter photo can serve many cats).
  Future<void> _editPhoto(String hash, PhotoEditMode mode) async {
    final bytes = store.imageBytes(hash);
    if (bytes == null) return;
    final edited = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) => PhotoEditScreen(bytes: bytes, mode: mode),
      ),
    );
    if (edited == null) return;
    await addCompressedImage(store, id, edited);
    if (!mounted) return;
    setState(() {});
  }

  /// The cat leaves this catalog for another one — so the page it was
  /// on has nothing left to show.
  Future<void> _moveToCatalog() async {
    final moved = await moveToAnotherCatalog(context, store, {id});
    if (moved != null && mounted) Navigator.of(context).pop();
  }

  Future<void> _deleteCat() async {
    final name = store.current(id, Keys.name) ?? context.t.unnamed;
    final sure = await _confirm(
      context,
      context.t.deleteQuestion(name),
      context.t.deleteCatBody,
    );
    if (!sure || !mounted) return;
    store.deleteCat(id);
    Navigator.of(context).pop();
  }

  /// "Add flier" on an existing missing cat: appends flier positions,
  /// IDs, and remarks from another flier of the same cat (#32).
  Future<void> _addFlier() async {
    await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => FlierCaptureScreen(store: store, existingCatId: id),
      ),
    );
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _seenHere() => _recordHere(seenHereNow);

  /// A poster of this cat hangs where the keeper stands (#85).
  Future<void> _flierHere() => _recordHere(flierHangsHere);

  Future<void> _recordHere(
    Future<LocationFailure?> Function(CatalogStore, String) record,
  ) async {
    final failure = await record(store, id);
    if (!mounted) return;
    if (failure != null) {
      await explainLocationFailure(context, failure);
      return;
    }
    paw(context);
    setState(() {});
  }

  Future<void> _mergeCat() async {
    final merged = await showMergeDialog(
      context: context,
      store: store,
      loserId: id,
      kindLabel: context.t.kindCat,
      candidates: store.cats(),
      merge: store.mergeCat,
    );
    if (merged && mounted) Navigator.of(context).pop();
  }

  bool _hasFamily() {
    final f = store.family(id);
    return f.mother != null ||
        f.father != null ||
        f.littermates.isNotEmpty ||
        f.siblings.isNotEmpty ||
        f.kittens.isNotEmpty;
  }

  Widget _familyRow(String label, List<String> catIds) => ListTile(
    dense: true,
    title: Text(label),
    subtitle: Wrap(
      spacing: 8,
      children: [
        for (final catId in catIds)
          ActionChip(
            avatar: CatAvatar(store: store, catId: catId, size: 24),
            label: Text(store.current(catId, Keys.name) ?? '?'),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CatDetailScreen(store: store, catId: catId),
                ),
              );
              if (mounted) setState(() {});
            },
          ),
      ],
    ),
  );

  List<Widget> _familyRows() {
    final f = store.family(id);
    return [
      if (f.mother case final mother?)
        _familyRow(context.t.starterMother, [mother]),
      if (f.father case final father?)
        _familyRow(context.t.starterFather, [father]),
      if (f.littermates.isNotEmpty)
        _familyRow(context.t.littermatesLabel, f.littermates),
      if (f.siblings.isNotEmpty)
        _familyRow(context.t.siblingsLabel, f.siblings),
      if (f.kittens.isNotEmpty) _familyRow(context.t.kittensLabel, f.kittens),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final name = store.current(id, Keys.name) ?? context.t.unnamed;
    final images = store.images(id);
    final profile = store.profileImage(id);
    final defs = store.visibleFieldDefs(scope: FieldScope.cat);
    final clowderId = store.current(id, Keys.clowder);
    final photosBlock = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          context.t.photos,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(8),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 160,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: images.length,
        itemBuilder: (context, i) {
          final hash = images[i];
          final photo = imageProviderFor(store, hash);
          // Tap = quick action (view full-size), long-press = menu
          // at the finger — the app-wide gesture convention.
          return GestureDetector(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PhotoViewerScreen(
                  store: store,
                  hashes: images,
                  initialIndex: i,
                  name: store.current(id, Keys.name) ?? 'cat',
                ),
              ),
            ),
            onLongPressStart: (d) => _imageMenu(hash, d.globalPosition),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (photo != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    // Decode at grid-tile size, not full resolution.
                    child: Image(
                      image: ResizeImage(photo, width: 480),
                      fit: BoxFit.cover,
                    ),
                  )
                else
                  // The entry is here, the bytes are not (a sync
                  // that never fetched them): say so instead of
                  // leaving a hole with a badge on it.
                  const MissingPhoto(),
                if (hash == profile)
                  const Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.star, color: Colors.amber),
                    ),
                  ),
                // Top start, because the profile star owns the end.
                const PositionedDirectional(
                  top: 0,
                  start: 0,
                  child: CatEarBadge(atStart: true),
                ),
              ],
            ),
          );
        },
      ),
    ];
    return PopScope(
      // Back leaves edit mode before it leaves the page.
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _editing = false);
      },
      child: Scaffold(
        appBar: pageBar(
          context,
          // Renaming lives in edit mode: the title becomes tappable there.
          title: _editing
              ? InkWell(onTap: _rename, child: Text(name))
              : Text(name),
          help: PageHelp('cat', store: store),
          menuSpotlightId: 'cat-menu',
          // In this order as far as the bar has room; the rest in ⋮.
          actions: [
            PageAction(
              icon: Icons.badge_outlined,
              label: context.t.card,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CardScreen(store: store, catId: id),
                ),
              ),
            ),
            PageAction(
              spotlightId: 'cat-edit',
              icon: _editing ? Icons.check : Icons.edit,
              label: _editing ? context.t.doneLabel : context.t.editLabel,
              onPressed: () => setState(() => _editing = !_editing),
            ),
            PageAction(
              icon: Icons.history,
              label: context.t.timeline,
              onPressed: _openTimeline,
            ),
            PageAction(
              spotlightId: 'cat-report',
              icon: Icons.medical_information_outlined,
              label: context.t.vetReportMenu,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VetReportScreen(store: store, catId: id),
                ),
              ),
            ),
            PageAction(
              spotlightId: 'cat-poster',
              icon: Icons.campaign_outlined,
              label: context.t.posterMenu,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MissingPosterScreen(store: store, catId: id),
                ),
              ),
            ),
            if (canMoveBetweenCatalogs)
              PageAction(
                icon: Icons.drive_file_move_outline,
                label: context.t.moveToCatalog,
                onPressed: _moveToCatalog,
              ),
            PageAction(
              icon: Icons.location_on_outlined,
              label: context.t.seenHereNow,
              onPressed: _seenHere,
            ),
            PageAction(
              icon: Icons.push_pin_outlined,
              label: context.t.flierHangsHere,
              onPressed: _flierHere,
            ),
            PageAction(
              icon: Icons.post_add,
              label: context.t.addFlier,
              onPressed: _addFlier,
            ),
            PageAction(
              icon: Icons.public,
              label: context.t.sharePublicly,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SharePubliclyScreen(store: store, catId: id),
                ),
              ),
            ),
            PageAction(
              icon: Icons.apps,
              label: context.t.shareWithApp,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CatAppSharesScreen(store: store, catId: id),
                ),
              ),
            ),
            PageAction(
              icon: store.isHidden(id)
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              label: store.isHidden(id)
                  ? context.t.unhideLabel
                  : context.t.hideLabel,
              onPressed: () {
                final wasHidden = store.isHidden(id);
                store.setHidden(id, !wasHidden);
                if (wasHidden || showHidden.value) {
                  setState(() {});
                } else {
                  Navigator.of(context).pop();
                }
              },
            ),
            PageAction(
              icon: Icons.merge,
              label: context.t.mergeInto,
              onPressed: _mergeCat,
            ),
            PageAction(
              icon: Icons.delete_outline,
              label: context.t.deleteCat,
              onPressed: _deleteCat,
            ),
          ],
        ),
        body: ListView(
          children: [
            // Read mode: the photos first, then what is due, then the rest;
            // edit mode keeps the fields on top and the photos last.
            if (!_editing) ...[...photosBlock, ..._plannedSection()],
            if (isDeceased(store, id))
              Padding(
                padding: const EdgeInsets.only(left: 16, top: 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Chip(
                    label: Text(
                      '${context.t.starterDeceased} · ${store.current(id, 'f:deceased')}',
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            WithCatEar(
              child: ListTile(
                leading: Icon(clowderId == null ? Icons.explore : Icons.home),
                title: Text(context.t.clowderLabel),
                subtitle: Text(
                  clowderId == null
                      ? context.t.strayNoClowder
                      : store.current(clowderId, Keys.name) ??
                            context.t.unnamed,
                ),
                trailing: _editing
                    ? const Icon(Icons.drive_file_move_outline)
                    : null,
                onTap: _editing ? _move : null,
                onLongPress: () => _openTimeline(field: Keys.clowder),
              ),
            ),
            const Divider(),
            FieldList(
              store: store,
              entityId: id,
              defs: defs,
              editing: _editing,
              onEdit: _editField,
              // The badge leads to the conflicts page, where the two
              // values are buttons on the row.
              onConflict: (_) async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ConflictsScreen(store: store),
                  ),
                );
                if (mounted) setState(() {});
              },
              // A correction or removal there shows here on return.
              onHistory: (def) async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FieldHistoryScreen(
                      store: store,
                      entityId: id,
                      def: def,
                    ),
                  ),
                );
                if (mounted) setState(() {});
              },
              onShowMap: _showOnMap,
              onLookup: (def, value) => openLookup(context, def, value),
              onGraph: (def) => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      FieldGraphScreen(store: store, entityId: id, def: def),
                ),
              ),
              onValueHistory: (def) => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      FieldHistoryScreen(store: store, entityId: id, def: def),
                ),
              ),
              // Long-press in read mode: this one field's editor, the page
              // stays as it is — fix what you just spotted (#46), nothing more.
              onReadLongPress: _editField,
              onAddField: () async {
                final created = await showNewFieldDialog(
                  context,
                  store,
                  initialScope: FieldScope.cat,
                );
                if (created && mounted) setState(() {});
              },
            ),
            if (_editing) ..._plannedSection(),
            if (_hasFamily()) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Text(
                  context.t.familySection,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              ..._familyRows(),
            ],
            if (_editing) ...[const Divider(), ...photosBlock],
            if (_adding case (final done, final total))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Column(
                  children: [
                    Text(context.t.addingPhotos(done + 1, total)),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: done / total),
                  ],
                ),
              ),
            const SizedBox(height: 80),
          ],
        ),
        // The one plus: photos three ways, plans three kinds.
        floatingActionButton: Spotlight(
          id: 'cat-reminder',
          child: AddFan(
            tooltip: context.t.addPhoto,
            items: [
              if (hasCamera)
                FanItem(
                  icon: Icons.photo_camera,
                  label: context.t.takePhoto,
                  onTap: () => _addPhotoFrom(ImageSource.camera),
                ),
              FanItem(
                icon: Icons.photo_library,
                label: context.t.chooseFromGallery,
                onTap: () => _addPhotoFrom(ImageSource.gallery),
              ),
              if (hasCamera)
                FanItem(
                  icon: Icons.movie_outlined,
                  label: context.t.fromVideo,
                  onTap: _addFromVideo,
                ),
              FanItem(
                icon: Icons.event,
                label: context.t.appointmentLabel,
                onTap: _addAppointment,
              ),
              FanItem(
                icon: Icons.alarm,
                label: context.t.reminderLabel,
                onTap: _addReminder,
              ),
              FanItem(
                icon: Icons.checklist,
                label: context.t.choreLabel,
                onTap: _addChore,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String message,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.t.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(context.t.delete),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> _askForText(
  BuildContext context,
  String title,
  String? initial,
) {
  final controller = TextEditingController(text: initial ?? '');
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: Text(context.t.save),
        ),
      ],
    ),
  );
}
