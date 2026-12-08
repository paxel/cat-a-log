import 'dart:convert';
import 'dart:typed_data';

import 'package:axt_protocol/axt_protocol.dart';

import '../store.dart';
import 'example_types.g.dart';

/// The AXT library's state in the catalog's own database (cat-1031), so a
/// received file and the entries it writes are one SQLite transaction.
class CatalogAxtStore implements AxtStore {
  final CatalogStore store;

  CatalogAxtStore(this.store);

  @override
  Future<Uint8List?> read(String key) async => store.axtRead(key);

  @override
  Future<void> write(String key, Uint8List value) async =>
      store.axtWrite(key, value);

  @override
  Future<void> delete(String key) async => store.axtDelete(key);

  @override
  Future<List<String>> list(String prefix) async => store.axtKeys(prefix);

  @override
  Future<T> transaction<T>(Future<T> Function() body) =>
      store.transactionAsync(body);
}

/// The full names of the AXT types cat(a)log sends and takes.
abstract final class AxtTypes {
  static const pet = 'axt.example.v1.Pet';
  static const appointment = 'axt.example.v1.Appointment';
  static const measurement = 'axt.example.v1.Measurement';
  static const task = 'axt.example.v1.Task';
  static const document = 'axt.example.v1.Document';
  static const person = 'axt.example.v1.Person';
  static const place = 'axt.example.v1.Place';

  static const all = [
    pet,
    appointment,
    measurement,
    task,
    document,
    person,
    place,
  ];
}

final Map<String, TypeDescription> _descriptions = {};

/// The description of the example type [name], one of [AxtTypes.all].
TypeDescription axtType(String name) => _descriptions.putIfAbsent(name, () {
      final json = axtExampleDescriptions[name];
      if (json == null) {
        throw ArgumentError.value(name, 'name', 'not a type cat(a)log sends');
      }
      return TypeDescription.fromJson(jsonDecode(json));
    });

/// What each taken type becomes, for the other app's user.
const Map<String, String> _purposes = {
  AxtTypes.pet: 'A Pet becomes a cat of the catalog, or updates the one '
      'the keeper matches it to.',
  AxtTypes.appointment: 'An Appointment becomes an appointment of the cats '
      'it is related to.',
  AxtTypes.measurement: 'A Measurement becomes a dated value of a cat, '
      'such as its weight.',
  AxtTypes.task: 'A Task becomes a chore of the cat it is related to.',
  AxtTypes.document: 'A Document with a picture becomes a photo of the cat '
      'it is related to.',
  AxtTypes.person: 'A Person becomes the responsible person of the home '
      'related to it.',
  AxtTypes.place: 'A Place becomes a home of the catalog, or updates the one '
      'the keeper matches it to.',
};

/// cat(a)log's manifest (AXT `spec/manifest.md`), without its revision.
Map<String, Object?> catlogManifest() => {
      'app_name': 'cat(a)log',
      'app_url': 'https://github.com/paxel/cat-a-log',
      'formats': [1],
      'takes': [
        for (final type in AxtTypes.all)
          {
            'type': type,
            'min_version': 1,
            'max_version': null,
            'purpose': _purposes[type] ?? '',
            'purpose_translations': <String, String>{},
          },
      ],
      'any_type': null,
      'sends': [
        for (final type in AxtTypes.all)
          {
            'type': type,
            'min_version': 1,
            'max_version': 1,
            'proposals': false,
          },
      ],
      'encryption_key': null,
      'relay': null,
    };

/// Opens the AXT node of [store]'s catalog on this device: its own AXT key,
/// its state in the catalog database, and the example types as readers.
Future<AxtNode> openAxtNode(CatalogStore store) => AxtNode.open(
      store: CatalogAxtStore(store),
      signingSeed: store.axtSeed,
      manifest: catlogManifest(),
      readers: [for (final type in AxtTypes.all) axtType(type)],
    );
