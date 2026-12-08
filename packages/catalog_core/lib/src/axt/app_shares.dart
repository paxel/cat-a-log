import 'dart:convert';
import 'dart:typed_data';

import 'package:axt_protocol/axt_protocol.dart';

import '../store.dart';
import 'appointment_records.dart';
import 'axt_node.dart';
import 'cat_records.dart';
import 'document_records.dart';
import 'measurement_records.dart';
import 'place_records.dart';
import 'task_records.dart';

/// What a share sends besides the Pets: the kinds the keeper ticks.
class ShareKinds {
  final bool appointments;
  final bool measurements;
  final bool tasks;
  final bool photos;

  /// The extension `catlog.v1.CatFields`: the catalog's own Fields.
  final bool fields;

  const ShareKinds({
    this.appointments = false,
    this.measurements = false,
    this.tasks = false,
    this.photos = false,
    this.fields = false,
  });

  ShareKinds copyWith({
    bool? appointments,
    bool? measurements,
    bool? tasks,
    bool? photos,
    bool? fields,
  }) =>
      ShareKinds(
        appointments: appointments ?? this.appointments,
        measurements: measurements ?? this.measurements,
        tasks: tasks ?? this.tasks,
        photos: photos ?? this.photos,
        fields: fields ?? this.fields,
      );

  Map<String, Object?> toJson() => {
        'appointments': appointments,
        'measurements': measurements,
        'tasks': tasks,
        'photos': photos,
        'fields': fields,
      };

  static ShareKinds fromJson(Map<String, Object?> json) => ShareKinds(
        appointments: json['appointments'] == true,
        measurements: json['measurements'] == true,
        tasks: json['tasks'] == true,
        photos: json['photos'] == true,
        fields: json['fields'] == true,
      );
}

/// An App Share (cat-1037): what one other app gets in its AXT files. It
/// stands: every later file to the app carries the current state of what
/// it names, and a Cat taken off it is withdrawn from the app.
class AppShare {
  /// The app's AXT key, as hexadecimal text.
  final String receiver;

  /// The name the app gave itself in its manifest.
  final String appName;

  /// The shared Cats, by entity id.
  final List<String> cats;
  final ShareKinds kinds;

  /// The share's "Share private data" switch.
  final bool includePrivate;

  const AppShare({
    required this.receiver,
    required this.appName,
    this.cats = const [],
    this.kinds = const ShareKinds(),
    this.includePrivate = false,
  });

  AppShare copyWith({
    List<String>? cats,
    ShareKinds? kinds,
    bool? includePrivate,
  }) =>
      AppShare(
        receiver: receiver,
        appName: appName,
        cats: cats ?? this.cats,
        kinds: kinds ?? this.kinds,
        includePrivate: includePrivate ?? this.includePrivate,
      );

  Map<String, Object?> toJson() => {
        'receiver': receiver,
        'app': appName,
        'cats': cats,
        'kinds': kinds.toJson(),
        'private': includePrivate,
      };

  static AppShare? fromJson(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return null;
      final receiver = json['receiver'];
      final cats = json['cats'];
      final kinds = json['kinds'];
      if (receiver is! String) return null;
      return AppShare(
        receiver: receiver,
        appName: json['app'] is String ? json['app'] as String : '',
        cats: cats is List ? cats.whereType<String>().toList() : const [],
        kinds: kinds is Map<String, Object?>
            ? ShareKinds.fromJson(kinds)
            : const ShareKinds(),
        includePrivate: json['private'] == true,
      );
    } on FormatException {
      return null;
    }
  }
}

const _sharePrefix = 'axtshare:';
const _appPrefix = 'axtapp:';
const _blockPrefix = 'axtblock:';

/// The App Shares and the known apps of a catalog on this device. Local:
/// until AXT's device sets, each device is a sender of its own.
extension AppShares on CatalogStore {
  List<AppShare> appShares() => [
        for (final (_, value) in localSettingsByPrefix(_sharePrefix))
          if (AppShare.fromJson(value) case final share?) share,
      ];

  AppShare? appShare(String receiver) {
    final raw = localSetting('$_sharePrefix$receiver');
    return raw == null ? null : AppShare.fromJson(raw);
  }

  void saveAppShare(AppShare share) => setLocalSetting(
      '$_sharePrefix${share.receiver}', jsonEncode(share.toJson()));

  void removeAppShare(String receiver) =>
      removeLocalSetting('$_sharePrefix$receiver');

  /// The apps this catalog has taken a file from, by key: their names.
  Map<String, String> knownApps() => {
        for (final (key, value) in localSettingsByPrefix(_appPrefix))
          key: value,
      };

  void rememberApp(String key, String name) =>
      setLocalSetting('$_appPrefix$key', name);

  /// The apps whose files the keeper blocked, by key: their names. A
  /// blocked app's files are dropped unread.
  Map<String, String> blockedApps() => {
        for (final (key, value) in localSettingsByPrefix(_blockPrefix))
          key: value,
      };

  bool isAppBlocked(String key) => localSetting('$_blockPrefix$key') != null;

  void blockApp(String key, String name) =>
      setLocalSetting('$_blockPrefix$key', name);

  void unblockApp(String key) => removeLocalSetting('$_blockPrefix$key');
}

/// The records of the Cats [cats] with the kinds [kinds] (cat-1037).
/// Deleted Cats are left out, so a share withdraws them.
({List<OutgoingRecord> records, List<String> tooLarge}) shareRecords(
  CatalogStore store,
  Iterable<String> cats, {
  required ShareKinds kinds,
  required bool includePrivate,
  required DateTime today,
}) {
  final ids = <String>{
    for (final id in cats)
      if (!store.isDeleted(store.resolveEntity(id))) store.resolveEntity(id),
  };
  final pet = axtType(AxtTypes.pet);
  final photos = kinds.photos
      ? documentRecords(store, ids, includePrivate: includePrivate)
      : null;
  return (
    records: [
      for (final cat in ids)
        OutgoingRecord(
          axtIdOf(cat),
          pet,
          petValue(store, cat,
              includePrivate: includePrivate, withFields: kinds.fields),
          // The extension goes only with its tick; the relations of the
          // other records point at Pets of the same file and stay anyway.
          withLinks: kinds.fields,
        ),
      // Where the Cats live and lived goes with them, as their Clowder
      // membership does in every share.
      ...placeRecords(store, ids, includePrivate: includePrivate),
      if (kinds.appointments) ...appointmentRecords(store, ids),
      if (kinds.measurements)
        ...measurementRecords(store, ids, includePrivate: includePrivate),
      if (kinds.tasks) ...taskRecords(store, ids, today),
      ...?photos?.records,
    ],
    tooLarge: photos?.tooLarge ?? const [],
  );
}

/// The hexadecimal text of a key as bytes; null for text that is not.
Uint8List? keyBytes(String hex) {
  if (hex.length != 64) return null;
  final bytes = Uint8List(32);
  for (var i = 0; i < 32; i++) {
    final b = int.tryParse(hex.substring(2 * i, 2 * i + 2), radix: 16);
    if (b == null) return null;
    bytes[i] = b;
  }
  return bytes;
}

/// Writes the AXT file of [share] for its app: the current state of what
/// it names, and the withdrawal of what it no longer does.
Future<({Uint8List file, List<String> tooLarge})> writeShareFile(
  CatalogStore store,
  AxtNode node,
  AppShare share, {
  required DateTime today,
}) async {
  final receiver = keyBytes(share.receiver);
  if (receiver == null) {
    throw ArgumentError.value(share.receiver, 'receiver', 'not a key');
  }
  final got = shareRecords(store, share.cats,
      kinds: share.kinds, includePrivate: share.includePrivate, today: today);
  final file = await node.writeFile(got.records, receiver: receiver);
  return (file: file, tooLarge: got.tooLarge);
}

/// Writes an export: an AXT file without a receiver, which any app can
/// read and answer. Nothing is withdrawn by a later one.
Future<({Uint8List file, List<String> tooLarge})> writeExportFile(
  CatalogStore store,
  AxtNode node,
  Iterable<String> cats, {
  required ShareKinds kinds,
  required bool includePrivate,
  required DateTime today,
}) async {
  final got = shareRecords(store, cats,
      kinds: kinds, includePrivate: includePrivate, today: today);
  return (file: await node.writeFile(got.records), tooLarge: got.tooLarge);
}
