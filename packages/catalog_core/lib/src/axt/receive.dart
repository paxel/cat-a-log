import 'dart:typed_data';

import 'package:avro/avro.dart';
import 'package:axt_protocol/axt_protocol.dart';

import '../appointments.dart';
import '../chores.dart';
import '../duplicates.dart';
import '../fields.dart';
import '../partial_date.dart';
import '../savepoints.dart';
import '../store.dart';
import '../units.dart';
import 'app_shares.dart';
import 'axt_node.dart';
import 'axt_values.dart';

/// Thrown to roll a dry run back: the preview reads a file without
/// keeping anything of it.
class _DryRun implements Exception {
  const _DryRun();
}

/// What a received record will become, as the preview shows it and the
/// keeper decides it (cat-1038).
class ReceivedRecord {
  final RecordChange change;

  /// The Cats the record's relations point at, by the Pets they hold:
  /// Pets of this file or Pets taken from the sender before.
  final List<String> relatedPets;

  ReceivedRecord(this.change, this.relatedPets);

  String get id => change.id;
  String? get type => change.type;
  Map<String, Object?>? get value => change.value;
  bool get withdrawn => change.value == null;
}

/// The keeper's choice for a received Measurement: a Field, a new one, or
/// none.
const newFieldChoice = '+new';

/// A received file read in a dry run, with the suggested matches the
/// keeper confirms or changes before it is applied (cat-1038).
class ReceivePlan {
  final FilePreview preview;
  final List<ReceivedRecord> records;

  /// For each received Pet: the Cat it updates, or null for a new Cat.
  final Map<String, String?> petChoice;

  /// For each received Measurement: the Field definition it goes to,
  /// [newFieldChoice] for a new Unit Value Field, or null to skip it.
  final Map<String, String?> fieldChoice;

  /// For each record related to no Pet: the Cat it goes to, or null to
  /// skip it.
  final Map<String, String?> assignChoice;

  /// For each received Place: the Clowder it updates, or null for a new
  /// Clowder (cat-1044).
  final Map<String, String?> placeChoice;

  ReceivePlan(this.preview, this.records, this.petChoice, this.fieldChoice,
      this.assignChoice,
      [Map<String, String?>? placeChoice])
      : placeChoice = placeChoice ?? {};

  /// The name the sender gave itself, or its short fingerprint.
  String get appName => preview.appName ?? preview.shortFingerprint;

  /// The Author of what this file writes: the app and its fingerprint.
  String get author => '$appName · ${preview.shortFingerprint}';
}

/// What applying a file did.
class ReceiveResult {
  final bool accepted;
  final List<String> touched;
  final Moment? moment;

  /// Records that could not be taken: a unit that does not convert, a
  /// type cat(a)log keeps nowhere yet, a record left unassigned.
  final List<String> skipped;

  const ReceiveResult(this.accepted, this.touched, this.moment, this.skipped);
}

// --------------------------------------------------------------- links

String _link(String sender, String id) => 'catlog/link/$sender/$id';
String _made(String sender, String id) => 'catlog/made/$sender/$id';
String _taken(String sender, String id) => 'catlog/taken/$sender/$id';

/// The Clowder whose responsible person the Person [id] is: the Place
/// that relates to it was taken into that Clowder.
String _responsibleOf(String sender, String id) =>
    'catlog/responsible/$sender/$id';

/// The catalog thing a received record became: a Cat, an appointment
/// group, an entry, a chore or a photo.
String? linkOf(CatalogStore store, String sender, String id) {
  final raw = store.axtRead(_link(sender, id));
  return raw == null ? null : String.fromCharCodes(raw);
}

void _setLink(CatalogStore store, String sender, String id, String target) =>
    store.axtWrite(_link(sender, id), Uint8List.fromList(target.codeUnits));

// ------------------------------------------------------------- planning

List<String> _relatedRecordIds(Map<String, Object?>? value) {
  final relations = value?['relations'];
  if (relations is! List) return const [];
  return [
    for (final r in relations)
      if (r is Map<String, Object?>)
        // The decoder gives the union's record as a plain map; a value
        // built here carries it as a Branch.
        if (switch (r['target']) {
          final Branch t => t.value,
          final Object? t => t,
        }
            case final Map<String, Object?> target)
          if (target['sender'] == null && target['id'] is String)
            target['id'] as String,
  ];
}

/// The Cat that best matches a received Pet, or null: a Pet taken before,
/// the same Chip ID, or the same name with nothing that disagrees.
String? suggestCat(CatalogStore store, String sender, ReceivedRecord pet) {
  final linked = linkOf(store, sender, pet.id);
  if (linked != null && !store.isDeleted(linked)) return linked;
  final value = pet.value ?? const {};
  final chip = normalizeId(value['microchip'] as String? ?? '');
  final name = (value['name'] as String? ?? '').trim().toLowerCase();
  String? byName;
  for (final cat in store.cats()) {
    final own = store.current(cat.id, Keys.userField('chipid'));
    if (chip.isNotEmpty && own != null && normalizeId(own) == chip) {
      return cat.id;
    }
    final close = editDistance(cat.name.trim().toLowerCase(), name);
    if (byName == null && name.isNotEmpty && close == 0) byName = cat.id;
  }
  return byName;
}

/// The Clowder that best matches a received Place, or null: a Place taken
/// before, or a Clowder of the same name.
String? suggestClowder(
    CatalogStore store, String sender, ReceivedRecord place) {
  final linked = linkOf(store, sender, place.id);
  if (linked != null && !store.isDeleted(linked)) return linked;
  final name = (place.value?['name'] as String? ?? '').trim().toLowerCase();
  if (name.isEmpty) return null;
  for (final c in store.clowders()) {
    if (c.name.trim().toLowerCase() == name) return c.id;
  }
  return null;
}

/// The Unit Value Field a received Measurement suggests: one of the same
/// Dimension and name, or null.
String? suggestField(CatalogStore store, ReceivedRecord m) {
  final value = m.value ?? const {};
  final unit = _units[value['unit']];
  final quantity = (value['quantity'] as String? ?? '').trim().toLowerCase();
  if (unit == null) return null;
  for (final def in store.fieldDefs(scope: FieldScope.cat)) {
    if (def.type == FieldType.unitValue &&
        def.unitDimension == unit.dimension &&
        def.name.trim().toLowerCase() == quantity) {
      return def.id;
    }
  }
  return null;
}

/// Reads [preview]'s file in a dry run, and suggests what each record
/// becomes. Nothing of the file is kept.
Future<ReceivePlan> planReceive(
    CatalogStore store, AxtNode node, FilePreview preview) async {
  final changes = <RecordChange>[];
  try {
    await store.transactionAsync(() async {
      await node.apply(preview,
          acceptSender: true,
          onRecord: (c) async => changes.add(c),
          currentValue: (sender, id) => _currentValue(store, sender, id));
      throw const _DryRun();
    });
  } on _DryRun {
    // Rolled back: the preview keeps nothing.
  }
  final sender = changes.firstOrNull?.sender ?? preview.sender;
  final pets = {
    for (final c in changes)
      if (c.type == AxtTypes.pet) c.id,
  };
  final records = [
    for (final c in changes)
      ReceivedRecord(c, [
        for (final id in _relatedRecordIds(c.value))
          if (pets.contains(id) || linkOf(store, sender, id) != null) id,
      ]),
  ];
  final petChoice = <String, String?>{};
  final fieldChoice = <String, String?>{};
  final assignChoice = <String, String?>{};
  final placeChoice = <String, String?>{};
  for (final r in records) {
    if (r.withdrawn) continue;
    switch (r.type) {
      case AxtTypes.pet:
        petChoice[r.id] = suggestCat(store, sender, r);
      case AxtTypes.place:
        placeChoice[r.id] = suggestClowder(store, sender, r);
      case AxtTypes.measurement:
        final linked = linkOf(store, sender, r.id);
        fieldChoice[r.id] = linked != null
            ? _fieldOfEntry(store, linked)
            : suggestField(store, r) ??
                (_units.containsKey(r.value?['unit']) ? newFieldChoice : null);
        if (r.relatedPets.isEmpty) assignChoice[r.id] = null;
      case AxtTypes.appointment || AxtTypes.task || AxtTypes.document:
        if (r.relatedPets.isEmpty && linkOf(store, sender, r.id) == null) {
          assignChoice[r.id] = null;
        }
    }
  }
  return ReceivePlan(
      preview, records, petChoice, fieldChoice, assignChoice, placeChoice);
}

String? _fieldOfEntry(CatalogStore store, String link) {
  final (device, dseq) = _entryRef(link);
  final e = store.entryById(device, dseq);
  if (e == null) return null;
  final slug = e.field.startsWith('f:') ? e.field.substring(2) : e.field;
  return 'fielddef:$slug';
}

(String, int) _entryRef(String link) {
  final at = link.lastIndexOf(':');
  return (link.substring(0, at), int.tryParse(link.substring(at + 1)) ?? -1);
}

// ----------------------------------------------------------- the values

/// What the keeper holds of a received record, for the library to tell
/// their own changes from the sender's: the value last taken, for a Pet
/// with the fields cat(a)log keeps read from the catalog. Null when the
/// keeper deleted or corrected what it became: their own wins.
Future<Map<String, Object?>?> _currentValue(
    CatalogStore store, String sender, String id) async {
  final raw = store.axtRead(_taken(sender, id));
  final link = linkOf(store, sender, id);
  if (raw == null || raw.length < 2) return null;
  final type = String.fromCharCodes(raw.sublist(1, 1 + raw[0]));
  final bytes = raw.sublist(1 + raw[0]);
  final Object? decoded;
  try {
    decoded = AvroCodec(writer: axtType(type).schema).decodeSingleObject(bytes);
  } on Object {
    return null;
  }
  if (decoded is! Map<String, Object?>) return null;
  final value = Map<String, Object?>.of(decoded);
  if (link == null || _gone(store, type, link)) return null;
  if (type == AxtTypes.pet) {
    final now = await _petFields(store, link);
    // Only the fields the catalog has: the others stay as taken.
    for (final MapEntry(:key, value: v) in now.entries) {
      if (v != null) value[key] = v;
    }
  }
  return value;
}

/// Whether the catalog thing a record became was deleted, ended or
/// corrected by the keeper.
bool _gone(CatalogStore store, String type, String link) {
  switch (type) {
    case AxtTypes.pet || AxtTypes.place || AxtTypes.person:
      return store.isDeleted(link);
    case AxtTypes.measurement:
      final (device, dseq) = _entryRef(link);
      final e = store.entryById(device, dseq);
      return e == null || e.voided;
    case AxtTypes.appointment:
      return _appointmentsOfGroup(store, link).isEmpty;
    case AxtTypes.task:
      final chore = _choreOf(store, link);
      return chore == null || chore.ended;
    case AxtTypes.document:
      final at = link.indexOf('|');
      return at < 0 ||
          !store.images(link.substring(0, at)).contains(link.substring(at + 1));
  }
  return false;
}

Future<Map<String, Object?>> _petFields(CatalogStore store, String cat) async {
  String? f(String slug) => store.current(cat, Keys.userField(slug));
  final birth = PartialDate.parse(f('birthdate'));
  return {
    'name': store.current(cat, Keys.name),
    'species': f('species'),
    'breed': f('breed'),
    'sex': switch (f('gender')) {
      'female' => 'FEMALE',
      'male' => 'MALE',
      'unknown' => 'UNKNOWN',
      _ => null,
    },
    'neutered': switch (f('neutered')) {
      'yes' => true,
      'no' => false,
      _ => null,
    },
    'birthday': birth == null
        ? null
        : {'year': birth.year, 'month': birth.month, 'day': birth.day},
    'microchip': f('chipid'),
    'notes': f('remarks'),
  };
}

void _keepTaken(CatalogStore store, RecordChange c) {
  final type = c.type;
  final value = c.value;
  if (type == null || value == null) {
    store.axtDelete(_taken(c.sender, c.id));
    return;
  }
  final Uint8List bytes;
  try {
    bytes = AvroCodec(writer: axtType(type).schema).encodeSingleObject(value);
  } on Object {
    return;
  }
  store.axtWrite(_taken(c.sender, c.id),
      Uint8List.fromList([type.length, ...type.codeUnits, ...bytes]));
}

// -------------------------------------------------------------- units

/// The UCUM units a received Measurement may carry, with the Dimension
/// and how a value in it becomes the base amount.
final Map<String, ({Dimension dimension, double Function(double) toBase})>
    _units = {
  'g': (dimension: Dimension.weight, toBase: (v) => v),
  'kg': (dimension: Dimension.weight, toBase: (v) => v * 1000),
  '[lb_av]': (dimension: Dimension.weight, toBase: (v) => v * 453.59237),
  'cm': (dimension: Dimension.length, toBase: (v) => v),
  'm': (dimension: Dimension.length, toBase: (v) => v * 100),
  '[in_i]': (dimension: Dimension.length, toBase: (v) => v * 2.54),
  'mL': (dimension: Dimension.volume, toBase: (v) => v),
  'L': (dimension: Dimension.volume, toBase: (v) => v * 1000),
  'Cel': (dimension: Dimension.temperature, toBase: (v) => v),
  '[degF]': (dimension: Dimension.temperature, toBase: (v) => (v - 32) / 1.8),
};

/// The Dimension of a unit a received Measurement may carry; null for a
/// unit cat(a)log cannot convert.
Dimension? receivedUnitDimension(Object? unit) => _units[unit]?.dimension;

// ------------------------------------------------------------- applying

/// Applies [plan]'s file as the keeper decided it, in one transaction with
/// a Moment before it (cat-1038). A first contact is applied only with
/// [acceptSender].
Future<ReceiveResult> applyReceive(
  CatalogStore store,
  AxtNode node,
  ReceivePlan plan, {
  required bool acceptSender,
  DateTime Function() clock = DateTime.now,
}) async {
  final before = store.currentSeq();
  final touched = <String>{};
  final skipped = <String>[];
  final result = await store.transactionAsync(() async {
    final changes = <RecordChange>[];
    final applied = await node.apply(plan.preview,
        acceptSender: acceptSender,
        onRecord: (c) async => changes.add(c),
        currentValue: (sender, id) => _currentValue(store, sender, id));
    if (!applied.accepted) return applied;
    final sender = changes.firstOrNull?.sender ?? plan.preview.sender;
    store.rememberApp(sender, plan.appName);
    await store.writingAs(plan.author, () async {
      // Pets and Places first: the other records find their Cats and
      // Clowders through them.
      const first = [AxtTypes.pet, AxtTypes.place];
      final ordered = [
        for (final type in first) ...changes.where((c) => c.type == type),
        ...changes.where((c) => !first.contains(c.type)),
      ];
      for (final c in ordered) {
        _keepTaken(store, c);
        final done = _take(store, plan, c, clock);
        if (done == null) {
          skipped.add(c.id);
        } else {
          touched.add(done);
        }
      }
      // Parents and stays last: a Mother may come after her kittens in
      // the file, and the Places after the Pets.
      for (final c in changes) {
        if (c.type == AxtTypes.pet) {
          _takeParents(store, c);
          _takeStays(store, c);
        }
      }
    });
    return applied;
  });
  final moment = momentFor(store,
      before: before,
      changed: store.currentSeq() != before,
      cause: MomentCause.import,
      label: plan.appName);
  return ReceiveResult(result.accepted, touched.toList(), moment, skipped);
}

/// Takes one record into the catalog; the entity it touched, or null when
/// it was skipped.
String? _take(CatalogStore store, ReceivePlan plan, RecordChange c,
    DateTime Function() clock) {
  final link = linkOf(store, c.sender, c.id);
  final value = c.value;
  if (value == null) return _withdraw(store, plan, c, link);
  // What the keeper removed stays removed: axt_protocol 0.2.0 reads a
  // missing current value as unchanged, so the guard is here.
  final type = c.type;
  if (link != null && type != null && _gone(store, type, link)) return null;
  return switch (type) {
    AxtTypes.pet => _takePet(store, plan, c, value, link),
    AxtTypes.place => _takePlace(store, plan, c, value, link),
    AxtTypes.person => _takePerson(store, c, value),
    AxtTypes.measurement => _takeMeasurement(store, plan, c, value, link),
    AxtTypes.appointment => _takeAppointment(store, plan, c, value, link),
    AxtTypes.task => _takeTask(store, plan, c, value, link, clock),
    AxtTypes.document => _takeDocument(store, plan, c, value, link),
    _ => null,
  };
}

/// The Cats a record belongs to: its related Pets as they were taken, or
/// the Cat the keeper assigned.
List<String> _catsOf(CatalogStore store, ReceivePlan plan, RecordChange c,
    Map<String, Object?> value) {
  final cats = <String>{
    for (final id in _relatedRecordIds(value))
      if (linkOf(store, c.sender, id) case final cat?)
        if (!store.isDeleted(cat)) cat,
  };
  if (cats.isEmpty) {
    final assigned = plan.assignChoice[c.id];
    if (assigned != null) cats.add(assigned);
  }
  return cats.toList();
}

String? _withdraw(
    CatalogStore store, ReceivePlan plan, RecordChange c, String? link) {
  if (link == null) return null;
  store.axtDelete(_link(c.sender, c.id));
  switch (c.type) {
    case AxtTypes.pet:
      // A Cat made from the Pet goes with it, unless the keeper wrote
      // anything on it; a Cat the keeper had before the match only loses
      // the link.
      final made = store.axtRead(_made(c.sender, c.id)) != null;
      store.axtDelete(_made(c.sender, c.id));
      final untouched = store
          .timeline(link, includeVoided: true)
          .every((e) => e.author == plan.author);
      if (made && untouched && !store.isDeleted(link)) store.deleteCat(link);
    case AxtTypes.measurement:
      final (device, dseq) = _entryRef(link);
      final e = store.entryById(device, dseq);
      if (e != null && !e.voided) store.removeEntry(e.seq);
    case AxtTypes.appointment:
      for (final a in _appointmentsOfGroup(store, link)) {
        store.deleteAppointment(a);
      }
    case AxtTypes.task:
      final chore = _choreOf(store, link);
      if (chore != null && !chore.ended) {
        store.updateChore(chore.copyWith(ended: true));
      }
    case AxtTypes.document:
      if (!_gone(store, AxtTypes.document, link)) {
        final at = link.indexOf('|');
        store.deleteImage(link.substring(0, at), link.substring(at + 1));
      }
  }
  return link;
}

String? _takePet(CatalogStore store, ReceivePlan plan, RecordChange c,
    Map<String, Object?> value, String? link) {
  final name = (value['name'] as String? ?? '').trim();
  var cat = link ?? plan.petChoice[c.id];
  if (cat == null || store.isDeleted(cat)) {
    cat = store.createCat(name.isEmpty ? '?' : name,
        species: (value['species'] as String? ?? '').isEmpty
            ? 'cat'
            : value['species'] as String);
    store.axtWrite(_made(c.sender, c.id), Uint8List.fromList([1]));
  }
  _setLink(store, c.sender, c.id, cat);
  void set(String field, String? v) {
    if (v == null || v.isEmpty) return;
    if (store.current(cat ?? '', field) == v) return;
    store.append(cat ?? '', field, v);
  }

  final birthday = value['birthday'];
  set(Keys.name, name);
  set('f:species', value['species'] as String?);
  set('f:breed', value['breed'] as String?);
  set(
      'f:gender',
      switch (value['sex']) {
        'FEMALE' => 'female',
        'MALE' => 'male',
        _ => null,
      });
  set(
      'f:neutered',
      switch (value['neutered']) {
        true => 'yes',
        false => 'no',
        _ => null,
      });
  if (birthday is Map<String, Object?>) {
    final year = birthday['year'];
    if (year is int) {
      set(
          'f:birthdate',
          PartialDate(year, birthday['month'] as int?, birthday['day'] as int?)
              .iso);
    }
  }
  set('f:chipid', value['microchip'] as String?);
  set('f:remarks', value['notes'] as String?);
  return cat;
}

/// The first text of [key] in the list [list] of a received value.
String? _firstOf(Object? list, String key) {
  if (list is! List) return null;
  for (final item in list) {
    if (item is! Map<String, Object?>) continue;
    final v = item[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
  }
  return null;
}

void _setOn(CatalogStore store, String entity, String field, String? v) {
  if (v == null || v.trim().isEmpty) return;
  if (store.current(entity, field) == v.trim()) return;
  store.append(entity, field, v.trim());
}

String? _takePlace(CatalogStore store, ReceivePlan plan, RecordChange c,
    Map<String, Object?> value, String? link) {
  final name = (value['name'] as String? ?? '').trim();
  var clowder = link ?? plan.placeChoice[c.id];
  if (clowder == null || store.isDeleted(clowder)) {
    clowder = store.createClowder(name.isEmpty ? '?' : name);
    store.axtWrite(_made(c.sender, c.id), Uint8List.fromList([1]));
  }
  _setLink(store, c.sender, c.id, clowder);
  _setOn(store, clowder, Keys.name, name);
  if (value['address'] case final Map<String, Object?> address) {
    _setOn(
        store,
        clowder,
        Keys.userField('address'),
        [
          for (final part in const [
            'street',
            'postal_code',
            'locality',
            'region',
            'country',
          ])
            if (address[part] case final String v when v.trim().isNotEmpty)
              v.trim(),
        ].join(', '));
  }
  _setOn(store, clowder, Keys.userField('phone'),
      _firstOf(value['phones'], 'number'));
  _setOn(store, clowder, Keys.userField('email'),
      _firstOf(value['emails'], 'address'));
  _setOn(store, clowder, Keys.userField('remarks'), value['notes'] as String?);
  if (value['position']
      case {
        'latitude': final double lat,
        'longitude': final double lon,
      }) {
    if (store.positionOf(clowder) != (lat, lon)) {
      store.append(clowder, CatalogStore.positionKey, '$lat,$lon');
    }
  }
  for (final person in _relatedRecordIds(value)) {
    store.axtWrite(_responsibleOf(c.sender, person),
        Uint8List.fromList(clowder.codeUnits));
  }
  return clowder;
}

/// A received Person becomes the responsible person of the Clowder whose
/// Place relates to it; a Person no Place points at is skipped.
String? _takePerson(
    CatalogStore store, RecordChange c, Map<String, Object?> value) {
  final raw = store.axtRead(_responsibleOf(c.sender, c.id));
  if (raw == null) return null;
  final clowder = String.fromCharCodes(raw);
  if (store.isDeleted(clowder)) return null;
  _setLink(store, c.sender, c.id, clowder);
  final display = (value['display_name'] as String? ?? '').trim();
  final name = display.isNotEmpty
      ? display
      : [
          for (final part in const [
            'prefix',
            'given_name',
            'middle_name',
            'family_name',
            'suffix',
          ])
            if (value[part] case final String v when v.trim().isNotEmpty)
              v.trim(),
        ].join(' ');
  _setOn(store, clowder, Keys.userField('responsible'), name);
  _setOn(store, clowder, Keys.userField('phone'),
      _firstOf(value['phones'], 'number'));
  _setOn(store, clowder, Keys.userField('email'),
      _firstOf(value['emails'], 'address'));
  return clowder;
}

/// The Mother and Father of a received Pet, from its relations of kind
/// `axt.parent` whose role is `mother` or `father` and whose Pet was taken
/// from the same app (cat-1045).
void _takeParents(CatalogStore store, RecordChange c) {
  final cat = linkOf(store, c.sender, c.id);
  if (cat == null || store.isDeleted(cat)) return;
  for (final (r, id) in _ownRelations(c.value, 'axt.parent')) {
    final role = switch (r['attributes']) {
      final Map<String, Object?> a => a['role'],
      _ => null,
    };
    if (role is! String || (role != 'mother' && role != 'father')) continue;
    final parent = linkOf(store, c.sender, id);
    if (parent == null || parent == cat || store.isDeleted(parent)) continue;
    _setOn(store, cat, Keys.userField(role), parent);
  }
}

/// The relations of [kind] in a received value whose target is a record
/// of the same sender, with that record's id.
Iterable<(Map<String, Object?>, String)> _ownRelations(
    Map<String, Object?>? value, String kind) sync* {
  final relations = value?['relations'];
  if (relations is! List) return;
  for (final r in relations) {
    if (r is! Map<String, Object?> || r['kind'] != kind) continue;
    final target = switch (r['target']) {
      final Branch t => t.value,
      final Object? t => t,
    };
    if (target is! Map<String, Object?> || target['sender'] != null) continue;
    if (target['id'] case final String id) yield (r, id);
  }
}

DateTime? _dayOf(Object? value) => switch (wallClockOf(value)) {
      final t? => DateTime(t.year, t.month, t.day),
      null => null,
    };

/// The stays of a received Pet, from its relations of kind
/// `axt.located_at` to Places taken from the same app, become Moves of its
/// Cat on their days; a Move the Cat already has on that day is not made
/// twice (cat-1046).
void _takeStays(CatalogStore store, RecordChange c) {
  final cat = linkOf(store, c.sender, c.id);
  if (cat == null || store.isDeleted(cat)) return;
  final stays = [
    for (final (r, id) in _ownRelations(c.value, 'axt.located_at'))
      if (linkOf(store, c.sender, id) case final clowder?)
        if (!store.isDeleted(clowder))
          if (_dayOf(r['start']) case final start?)
            (clowder: clowder, start: start, end: _dayOf(r['end'])),
  ]..sort((a, b) => a.start.compareTo(b.start));
  bool has(String? clowder, DateTime day) =>
      store.fieldHistory(cat, Keys.clowder).any((e) =>
          _dayOf(floatingDateTime(e.date.toLocal())) == day &&
          switch (e.value) {
                final v? => store.resolveEntity(v),
                null => null,
              } ==
              clowder);
  for (final (i, stay) in stays.indexed) {
    if (!has(stay.clowder, stay.start)) {
      store.moveCat(cat, stay.clowder, date: stay.start);
    }
    final end = stay.end;
    final next = stays.elementAtOrNull(i + 1);
    // A stay that ended without another one beginning that day left the
    // Cat with no Clowder.
    if (end != null && next?.start != end && !has(null, end)) {
      store.moveCat(cat, null, date: end);
    }
  }
}

String? _takeMeasurement(CatalogStore store, ReceivePlan plan, RecordChange c,
    Map<String, Object?> value, String? link) {
  final unit = _units[value['unit']];
  final amount = value['value'];
  final at = wallClockOf(value['measured_at']);
  if (unit == null || amount is! num || at == null) return null;
  final cats = _catsOf(store, plan, c, value);
  final cat = cats.firstOrNull;
  if (cat == null) return null;
  var def = plan.fieldChoice[c.id];
  if (def == newFieldChoice) {
    final quantity = (value['quantity'] as String? ?? '').trim();
    def = store.defineField(
        quantity.isEmpty ? unit.dimension.name : quantity, FieldType.unitValue,
        scope: FieldScope.cat, dimension: unit.dimension);
    // The next Measurement of the same quantity finds the new Field.
    for (final r in plan.records) {
      if (plan.fieldChoice[r.id] == newFieldChoice &&
          r.value?['quantity'] == value['quantity'] &&
          _units[r.value?['unit']]?.dimension == unit.dimension) {
        plan.fieldChoice[r.id] = def;
      }
    }
  }
  if (def == null) return null;
  final match = store.fieldDefs().where((d) => d.id == def).firstOrNull;
  if (match == null || match.unitDimension != unit.dimension) return null;
  final base = unit.toBase(amount.toDouble());
  final text =
      base == base.roundToDouble() ? '${base.round()}' : base.toString();
  if (link != null) {
    final (device, dseq) = _entryRef(link);
    final old = store.entryById(device, dseq);
    if (old != null && !old.voided) {
      if (old.value == text && old.date == at.toUtc()) return cat;
      store.removeEntry(old.seq);
    }
  }
  store.append(cat, match.key, text, date: at);
  final e = store.entryBySeq(store.currentSeq());
  if (e != null) _setLink(store, c.sender, c.id, '${e.device}:${e.dseq}');
  return cat;
}

List<Appointment> _appointmentsOfGroup(CatalogStore store, String group) => [
      for (final a in store.openAppointments())
        if ((a.group ?? a.id) == group) a,
    ];

String? _takeAppointment(CatalogStore store, ReceivePlan plan, RecordChange c,
    Map<String, Object?> value, String? link) {
  final start = wallClockOf(value['start']);
  if (start == null) return null;
  final cats = _catsOf(store, plan, c, value);
  if (cats.isEmpty) return null;
  final allDay = value['all_day'] == true;
  final reminders = value['reminders'];
  final first = reminders is List ? reminders.firstOrNull : null;
  final alert = switch (first) {
    {'days': -1} => AppointmentAlert.dayBefore,
    {'millis': final int ms} when ms < 0 => AppointmentAlert.hourBefore,
    _ => AppointmentAlert.none,
  };
  final draft = Appointment(
    id: '',
    entity: cats.first,
    date: DateTime(start.year, start.month, start.day),
    time: allDay ? null : (hour: start.hour, minute: start.minute),
    title: value['title'] as String? ?? '',
    notes: value['notes'] as String? ?? '',
    alert: alert,
  );
  final existing =
      link == null ? const <Appointment>[] : _appointmentsOfGroup(store, link);
  if (existing.firstOrNull case final a?) {
    store.updateAppointmentGroup(a.copyWith(
      date: draft.date,
      time: draft.time,
      clearTime: draft.time == null,
      title: draft.title,
      notes: draft.notes,
      alert: draft.alert,
    ));
    final have = {for (final e in existing) e.entity};
    final missing = [
      for (final cat in cats)
        if (!have.contains(cat)) cat
    ];
    if (missing.isNotEmpty) store.addToAppointmentGroup(a, missing);
    return cats.first;
  }
  final made = store.createAppointments(draft, cats);
  if (made.firstOrNull case final a?) {
    _setLink(store, c.sender, c.id, a.group ?? a.id);
  }
  return cats.first;
}

Chore? _choreOf(CatalogStore store, String link) {
  final at = link.indexOf('|');
  if (at < 0) return null;
  final cat = link.substring(0, at);
  final id = link.substring(at + 1);
  return store
      .choresOf(cat, includeEnded: true)
      .where((ch) => ch.id == id)
      .firstOrNull;
}

const _weekdays = {
  'MO': DateTime.monday,
  'TU': DateTime.tuesday,
  'WE': DateTime.wednesday,
  'TH': DateTime.thursday,
  'FR': DateTime.friday,
  'SA': DateTime.saturday,
  'SU': DateTime.sunday,
};

/// The chore schedule an RRULE asks for, or null when it asks for one a
/// chore cannot follow (COUNT, UNTIL, BYMONTHDAY and the like).
ChoreSchedule? scheduleOfRrule(String rule) {
  final parts = <String, String>{};
  for (final p in rule.split(';')) {
    final eq = p.indexOf('=');
    if (eq <= 0) return null;
    parts[p.substring(0, eq).toUpperCase()] = p.substring(eq + 1);
  }
  final interval = int.tryParse(parts.remove('INTERVAL') ?? '1');
  final freq = parts.remove('FREQ');
  final byDay = parts.remove('BYDAY');
  parts.remove('WKST');
  if (parts.isNotEmpty || interval == null || interval < 1) return null;
  if (byDay != null) {
    if (freq != 'WEEKLY' || interval != 1) return null;
    final days = <int>{};
    for (final d in byDay.split(',')) {
      final day = _weekdays[d];
      if (day == null) return null;
      days.add(day);
    }
    return ChoreSchedule.weekdays(days);
  }
  return switch (freq) {
    'DAILY' => interval == 1
        ? const ChoreSchedule.daily()
        : ChoreSchedule.everyDays(interval),
    'WEEKLY' => ChoreSchedule.every(interval, ChoreUnit.weeks),
    'MONTHLY' => ChoreSchedule.every(interval, ChoreUnit.months),
    'YEARLY' => ChoreSchedule.every(interval, ChoreUnit.years),
    _ => null,
  };
}

String? _takeTask(CatalogStore store, ReceivePlan plan, RecordChange c,
    Map<String, Object?> value, String? link, DateTime Function() clock) {
  final cats = _catsOf(store, plan, c, value);
  final cat = cats.firstOrNull;
  if (cat == null) return null;
  final due = wallClockOf(value['due']);
  final rule = value['repeat'];
  final schedule = rule is String
      ? scheduleOfRrule(rule) ?? const ChoreSchedule.once()
      : const ChoreSchedule.once();
  final allDay = value['due_all_day'] == true || due == null;
  final title = value['title'] as String? ?? '';
  final existing = link == null ? null : _choreOf(store, link);
  if (existing != null) {
    store.updateChore(existing.copyWith(
      title: title,
      schedule: schedule,
      time: allDay ? null : (hour: due.hour, minute: due.minute),
      clearTime: allDay,
      due: schedule.repeat == ChoreRepeat.once ? due : null,
      clearDue: schedule.repeat != ChoreRepeat.once || due == null,
    ));
    return cat;
  }
  final made = store.createChore(Chore(
    id: '',
    entity: cat,
    title: title,
    schedule: schedule,
    start: due ?? clock(),
    time: allDay ? null : (hour: due.hour, minute: due.minute),
    due: schedule.repeat == ChoreRepeat.once ? due : null,
  ));
  _setLink(store, c.sender, c.id, '$cat|${made.id}');
  return cat;
}

String? _takeDocument(CatalogStore store, ReceivePlan plan, RecordChange c,
    Map<String, Object?> value, String? link) {
  final type = value['media_type'] as String? ?? '';
  final content = value['content'];
  if (!type.startsWith('image/') || content is! Uint8List) return null;
  final cats = _catsOf(store, plan, c, value);
  final cat = cats.firstOrNull;
  if (cat == null) return null;
  if (link != null) return cat;
  final Uint8List jpeg;
  try {
    jpeg = type == 'image/jpeg' ? content : CatalogStore.compressImage(content);
  } on Object {
    return null;
  }
  final hash = store.addImage(cat, jpeg);
  _setLink(store, c.sender, c.id, '$cat|$hash');
  return cat;
}
