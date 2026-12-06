import 'dart:io';

import 'package:catalog_core/catalog_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../axt_files.dart';
import '../import_summary.dart';
import '../l10n.dart';
import '../notes.dart';
import '../share.dart';
import '../private_temp.dart';
import '../layout.dart';

/// "Messenger": the whole catalog as one .catsync file through WhatsApp,
/// Signal, mail — anything that moves files.
class MessengerScreen extends StatefulWidget {
  final CatalogStore store;

  const MessengerScreen({super.key, required this.store});

  @override
  State<MessengerScreen> createState() => _MessengerScreenState();
}

class _MessengerScreenState extends State<MessengerScreen> {
  bool _includePrivate = false;

  Future<void> _shareBundle() async {
    final t = context.t;
    try {
      final stamp = clockNow().toIso8601String().substring(0, 10);
      await withPrivateFile('catlog-$stamp.catsync', (path) async {
        writeBundle(widget.store, path, includePrivate: _includePrivate);
        if (!mounted) return;
        // iPads need the popover anchor or the share throws (#43).
        await shareFiles(context, [XFile(path, mimeType: 'application/zip')]);
      });
    } catch (e) {
      noteFailed(t.syncFailed('$e'), detail: '$e');
    }
  }

  Future<void> _importBundle() async {
    final t = context.t;
    final picked = await FilePicker.pickFile();
    final path = picked?.path;
    if (path == null || !mounted || !widget.store.isOpen) return;
    try {
      final imported = importWithMoment(
        widget.store,
        path,
        label: path.split(Platform.pathSeparator).last,
      );
      final result = imported.result;
      if (!mounted) return;
      if (needsAttention(result.report)) {
        await showImportSummary(
          context,
          widget.store,
          result.applied,
          undo: imported.moment,
          report: result.report,
        );
      } else {
        NoteQueue.instance.add(
          arrivalNote(
            context,
            widget.store,
            result.applied,
            undo: imported.moment,
            report: result.report,
          ),
        );
      }
    } on UnsupportedBundleFormat {
      noteFailed(t.bundleNewerError);
    } catch (e) {
      noteFailed(t.notACatlogFile, detail: '$e');
    }
  }

  Future<void> _openAxt() async {
    final picked = await FilePicker.pickFile();
    final path = picked?.path;
    if (path == null || !mounted || !widget.store.isOpen) return;
    await openAxtPath(context, widget.store, path);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Scaffold(
      appBar: pageBar(
        context,
        title: Text(t.syncChooserMessenger),
        help: PageHelp('messenger', store: widget.store),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(t.byMessengerExplainer),
          const SizedBox(height: 12),
          SwitchListTile(
            value: _includePrivate,
            onChanged: (v) => setState(() => _includePrivate = v),
            secondary: Icon(
              _includePrivate ? Icons.lock_open : Icons.lock_outline,
            ),
            title: Text(t.includePrivate),
            contentPadding: EdgeInsets.zero,
          ),
          const Divider(height: 24),
          FilledButton.icon(
            onPressed: _shareBundle,
            icon: const Icon(Icons.ios_share),
            label: Text(t.shareBundle),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _importBundle,
            icon: const Icon(Icons.download),
            label: Text(t.importBundle),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _openAxt,
            icon: const Icon(Icons.file_open_outlined),
            label: Text(t.openAxtFile),
          ),
        ],
      ),
    );
  }
}
