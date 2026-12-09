import 'dart:io';
import 'dart:typed_data';

import 'package:catalog_core/catalog_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'import_summary.dart';
import 'l10n.dart';
import 'notes.dart';
import 'private_temp.dart';
import 'screens/axt_preview_screen.dart';
import 'share.dart';

/// The media type of an AXT file.
const axtMediaType = 'application/vnd.axt';

/// Opens an AXT file into [store] (cat-1038, cat-1039): the preview page
/// first, then what the keeper confirmed, with a Moment to undo it.
Future<void> openAxtFile(
  BuildContext context,
  CatalogStore store,
  Uint8List bytes,
) async {
  final t = context.t;
  final AxtNode node;
  final FilePreview preview;
  try {
    node = await openAxtNode(store);
    preview = await node.inspect(bytes);
  } on Object catch (e) {
    noteFailed(t.notAnAxtFile, detail: '$e');
    return;
  }
  final name = preview.appName ?? preview.shortFingerprint;
  if (store.isAppBlocked(preview.sender)) {
    noteFailed(t.axtAppBlocked(name));
    return;
  }
  final ReceivePlan plan;
  try {
    plan = await planReceive(store, node, preview);
  } on Object catch (e) {
    noteFailed(t.notAnAxtFile, detail: '$e');
    return;
  }
  if (!context.mounted) return;
  final take = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => AxtPreviewScreen(store: store, plan: plan),
    ),
  );
  if (take != true || !context.mounted || !store.isOpen) return;
  final before = store.currentSeq();
  final ReceiveResult result;
  try {
    result = await applyReceive(store, node, plan, acceptSender: true);
  } on Object catch (e) {
    noteFailed(t.notAnAxtFile, detail: '$e');
    return;
  }
  if (result.skipped.isNotEmpty) noteDone(t.axtLeftOut(result.skipped.length));
  final applied = store.entriesAfter(before);
  if (!context.mounted) return;
  if (applied.isEmpty) {
    noteDone(t.axtNothingNew(plan.appName));
    return;
  }
  await showImportSummary(context, store, applied, undo: result.moment);
}

/// Whether the file at [path] starts like an AXT file (an Avro object
/// container): a platform copy may have lost the `.axt` of its name.
bool looksLikeAxt(String path) {
  try {
    final head = File(path).openSync();
    try {
      final magic = head.readSync(4);
      return magic.length == 4 &&
          magic[0] == 0x4f &&
          magic[1] == 0x62 &&
          magic[2] == 0x6a &&
          magic[3] == 0x01;
    } finally {
      head.closeSync();
    }
  } on FileSystemException {
    return false;
  }
}

/// Opens the AXT file at [path].
Future<void> openAxtPath(
  BuildContext context,
  CatalogStore store,
  String path,
) async {
  final Uint8List bytes;
  try {
    bytes = File(path).readAsBytesSync();
  } on FileSystemException catch (e) {
    noteFailed(context.t.notAnAxtFile, detail: '$e');
    return;
  }
  if (!context.mounted) return;
  await openAxtFile(context, store, bytes);
}

Future<void> _send(
  BuildContext context,
  String name,
  Future<({Uint8List file, List<String> tooLarge})> Function(AxtNode) write,
  CatalogStore store,
) async {
  final t = context.t;
  try {
    final written = await write(await openAxtNode(store));
    await withPrivateFile(name, (path) async {
      File(path).writeAsBytesSync(written.file);
      if (!context.mounted) return;
      await shareFiles(context, [XFile(path, mimeType: axtMediaType)]);
    });
    if (written.tooLarge.isNotEmpty) {
      noteDone(t.axtPhotosTooLarge(written.tooLarge.length));
    }
  } on Object catch (e) {
    noteFailed(t.syncFailed('$e'), detail: '$e');
  }
}

String _stamp() => clockNow().toIso8601String().substring(0, 10);

/// Writes the file of [share] and hands it to the share sheet.
Future<void> sendShareFile(
  BuildContext context,
  CatalogStore store,
  AppShare share,
) => _send(
  context,
  'catlog-${_stamp()}.axt',
  (node) => writeShareFile(store, node, share, today: clockNow()),
  store,
);

/// Writes an export of [cats] for any app: the Pets with their
/// appointments, values and chores, nothing private.
Future<void> exportAxtFile(
  BuildContext context,
  CatalogStore store,
  List<String> cats,
) => _send(
  context,
  'catlog-${_stamp()}.axt',
  (node) => writeExportFile(
    store,
    node,
    cats,
    kinds: const ShareKinds(
      appointments: true,
      measurements: true,
      tasks: true,
    ),
    includePrivate: false,
    today: clockNow(),
  ),
  store,
);
