import 'package:catalog_core/catalog_core.dart';
import 'package:material_ui/material_ui.dart';

import '../axt_files.dart';
import '../l10n.dart';
import '../layout.dart';
import '../notes.dart';
import 'scan_screen.dart';

/// "Shares with apps" (cat-1039): the apps of other people this catalog
/// sends AXT files to, and the apps whose files are blocked. An app shows
/// up once a file from it was opened: its key comes with the file.
class AppSharesScreen extends StatefulWidget {
  final CatalogStore store;

  const AppSharesScreen({super.key, required this.store});

  @override
  State<AppSharesScreen> createState() => _AppSharesScreenState();
}

class _AppSharesScreenState extends State<AppSharesScreen> {
  CatalogStore get store => widget.store;

  Future<void> _open(String key, String name) async {
    final share = store.appShare(key) ?? AppShare(receiver: key, appName: name);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AppShareScreen(store: store, share: share),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _unblock(String key, String name) async {
    final t = context.t;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.unblockAppTitle(name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t.unblockApp),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    store.unblockApp(key);
    setState(() {});
  }

  /// Pairs this phone with cat(a)log on a computer (cat-1047): scans the
  /// computer's join code, shows this phone's fingerprint while the
  /// computer's keeper compares it, and says how it ended.
  Future<void> _pairWithComputer() async {
    final t = context.t;
    final text = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ScanScreen()));
    if (text == null || !mounted) return;
    if (!await isAxtJoinCode(text)) {
      noteFailed(t.notAPairingCode);
      return;
    }
    final fingerprint = await axtOwnFingerprint(store);
    if (!mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final waiting = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(t.pairWithComputer),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t.pairCheckFingerprint(fingerprint)),
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
        ),
      ),
    );
    AxtJoinOutcome? outcome;
    Object? error;
    try {
      outcome = await joinAxtSet(store, text);
    } on Object catch (e) {
      error = e;
    }
    navigator.pop();
    await waiting;
    switch (outcome) {
      case AxtJoinOutcome.joined:
        noteDone(t.devicesPaired);
      case AxtJoinOutcome.rejected:
        noteFailed(t.devicesNotPaired);
      case AxtJoinOutcome.unreachable:
        noteFailed(t.syncUnreachable);
      case null:
        noteFailed(
          error is StateError ? t.alreadyPaired : t.devicesNotPaired,
          detail: '$error',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final shares = {for (final s in store.appShares()) s.receiver: s};
    final apps = {
      ...store.knownApps(),
      for (final s in shares.values) s.receiver: s.appName,
    };
    final blocked = store.blockedApps();
    return Scaffold(
      appBar: pageBar(context, title: Text(t.sharesWithApps)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(t.appSharesExplainer),
          ),
          if (apps.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(t.noAppsYet),
            ),
          for (final MapEntry(:key, value: name) in apps.entries)
            if (!blocked.containsKey(key))
              ListTile(
                leading: const Icon(Icons.apps),
                title: Text(name),
                subtitle: Text(t.axtSharedCount(shares[key]?.cats.length ?? 0)),
                onTap: () => _open(key, name),
              ),
          if (blocked.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                t.blockedApps,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            for (final MapEntry(:key, value: name) in blocked.entries)
              ListTile(
                leading: const Icon(Icons.block),
                title: Text(name),
                onTap: () => _unblock(key, name),
              ),
          ],
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.computer),
            title: Text(t.pairWithComputer),
            subtitle: Text(t.pairWithComputerSub),
            onTap: _pairWithComputer,
          ),
        ],
      ),
    );
  }
}

/// One App Share: which cats, what goes along, private or not. Save keeps
/// it; Send writes the file and hands it to the share sheet.
class AppShareScreen extends StatefulWidget {
  final CatalogStore store;
  final AppShare share;

  const AppShareScreen({super.key, required this.store, required this.share});

  @override
  State<AppShareScreen> createState() => _AppShareScreenState();
}

class _AppShareScreenState extends State<AppShareScreen> {
  late AppShare _share = widget.share;
  CatalogStore get store => widget.store;

  void _save() {
    store.saveAppShare(_share);
    Navigator.of(context).pop();
  }

  Future<void> _send() async {
    store.saveAppShare(_share);
    await sendShareFile(context, store, _share);
  }

  Future<void> _stop() async {
    final t = context.t;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.stopSharingTitle(_share.appName)),
        content: Text(t.stopSharingBody),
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
            child: Text(t.stopSharing),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    store.removeAppShare(_share.receiver);
    Navigator.of(context).pop();
  }

  void _kinds(ShareKinds kinds) =>
      setState(() => _share = _share.copyWith(kinds: kinds));

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final kinds = _share.kinds;
    final ticked = _share.cats.toSet();
    return Scaffold(
      appBar: pageBar(
        context,
        title: Text(_share.appName),
        actions: [PageAction.labelled(label: t.save, onPressed: _save)],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(t.cats, style: Theme.of(context).textTheme.titleSmall),
          ),
          for (final cat in store.cats())
            CheckboxListTile(
              value: ticked.contains(cat.id),
              title: Text(cat.name),
              onChanged: (v) => setState(
                () => _share = _share.copyWith(
                  cats: [
                    for (final id in _share.cats)
                      if (id != cat.id) id,
                    if (v ?? false) cat.id,
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              t.shareWhatGoes,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          CheckboxListTile(
            value: kinds.appointments,
            title: Text(t.shareKindAppointments),
            onChanged: (v) => _kinds(kinds.copyWith(appointments: v)),
          ),
          CheckboxListTile(
            value: kinds.measurements,
            title: Text(t.shareKindMeasurements),
            onChanged: (v) => _kinds(kinds.copyWith(measurements: v)),
          ),
          CheckboxListTile(
            value: kinds.tasks,
            title: Text(t.shareKindChores),
            onChanged: (v) => _kinds(kinds.copyWith(tasks: v)),
          ),
          CheckboxListTile(
            value: kinds.photos,
            title: Text(t.photos),
            onChanged: (v) => _kinds(kinds.copyWith(photos: v)),
          ),
          CheckboxListTile(
            value: kinds.fields,
            title: Text(t.shareKindFields),
            onChanged: (v) => _kinds(kinds.copyWith(fields: v)),
          ),
          SwitchListTile(
            value: _share.includePrivate,
            secondary: Icon(
              _share.includePrivate ? Icons.lock_open : Icons.lock_outline,
            ),
            title: Text(t.includePrivate),
            onChanged: (v) =>
                setState(() => _share = _share.copyWith(includePrivate: v)),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilledButton.icon(
              onPressed: _send,
              icon: const Icon(Icons.ios_share),
              label: Text(t.sendAxtFile),
            ),
          ),
          if (store.appShare(_share.receiver) != null) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: _stop,
                icon: const Icon(Icons.link_off),
                label: Text(t.stopSharing),
              ),
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// "Share with an app" from a Cat's page (cat-1039): the box of an app
/// puts this cat in its share or takes it out; the row opens the share;
/// the button below writes a file for any app.
class CatAppSharesScreen extends StatefulWidget {
  final CatalogStore store;
  final String catId;

  const CatAppSharesScreen({
    super.key,
    required this.store,
    required this.catId,
  });

  @override
  State<CatAppSharesScreen> createState() => _CatAppSharesScreenState();
}

class _CatAppSharesScreenState extends State<CatAppSharesScreen> {
  CatalogStore get store => widget.store;

  AppShare _shareOf(String key, String name) =>
      store.appShare(key) ?? AppShare(receiver: key, appName: name);

  void _tick(String key, String name, bool on) {
    final share = _shareOf(key, name);
    store.saveAppShare(
      share.copyWith(
        cats: [
          for (final id in share.cats)
            if (id != widget.catId) id,
          if (on) widget.catId,
        ],
      ),
    );
    setState(() {});
  }

  Future<void> _open(String key, String name) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            AppShareScreen(store: store, share: _shareOf(key, name)),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final blocked = store.blockedApps();
    final apps = {
      ...store.knownApps(),
      for (final s in store.appShares()) s.receiver: s.appName,
    }..removeWhere((key, _) => blocked.containsKey(key));
    return Scaffold(
      appBar: pageBar(
        context,
        title: Text(store.current(widget.catId, Keys.name) ?? t.unnamed),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(t.shareWithAppExplainer),
          ),
          if (apps.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(t.noAppsYet),
            ),
          for (final MapEntry(:key, value: name) in apps.entries)
            ListTile(
              leading: Checkbox(
                value:
                    store.appShare(key)?.cats.contains(widget.catId) ?? false,
                onChanged: (v) => _tick(key, name, v ?? false),
              ),
              title: Text(name),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(key, name),
            ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              onPressed: () => exportAxtFile(context, store, [widget.catId]),
              icon: const Icon(Icons.ios_share),
              label: Text(t.exportAxtFile),
            ),
          ),
        ],
      ),
    );
  }
}
