import 'dart:convert';

import 'package:avro/avro.dart';
import 'package:axt_protocol/axt_protocol.dart';
import 'package:crypto/crypto.dart';

import '../fields.dart';
import '../partial_date.dart';
import '../store.dart';
import 'axt_node.dart';
import 'axt_values.dart';
import 'place_records.dart';

/// The name of cat(a)log's extension of a Pet: the catalog's own Fields.
const catFieldsType = 'catlog.v1.CatFields';

final _uuid =
    RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');

/// The AXT record id of an entity or other thing of the catalog (cat-1032).
///
/// A Cat made since ids are UUIDs (`cat:<uuid>`) keeps its own; anything
/// else gets a UUID derived from its id, the same on every call, so a
/// record sent twice is the same record.
String axtIdOf(String id) {
  final colon = id.indexOf(':');
  final tail = colon < 0 ? id : id.substring(colon + 1);
  if (_uuid.hasMatch(tail)) return tail;
  final h = sha256.convert(utf8.encode('catlog:$id')).bytes;
  final b = [
    for (var i = 0; i < 16; i++) h.elementAtOrNull(i) ?? 0,
  ];
  // Version 8 (RFC 9562, custom), variant 10.
  b[6] = (b[6] & 0x0f) | 0x80;
  b[8] = (b[8] & 0x3f) | 0x80;
  final x = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${x.substring(0, 8)}-${x.substring(8, 12)}-${x.substring(12, 16)}-'
      '${x.substring(16, 20)}-${x.substring(20)}';
}

/// The slugs of the Cat Fields that a Pet carries in its own fields.
const petFieldSlugs = {
  'species',
  'breed',
  'gender',
  'neutered',
  'birthdate',
  'chipid',
  'remarks',
};

/// The Cat Fields that go into [catFieldsType]: every Field of Cats that
/// the Pet does not hold itself, apart from Unit Values (they travel as
/// Measurements) and links to other Cats (Mother and Father go as
/// relations, cat-1045).
List<FieldDef> extensionFields(CatalogStore store) => [
      for (final def in store.fieldDefs(scope: FieldScope.cat))
        if (!petFieldSlugs.contains(def.slug) &&
            def.type != FieldType.unitValue &&
            def.type != FieldType.cat)
          def,
    ];

/// The Avro name of a Field in the extension: its slug, which holds only
/// `a-z`, `0-9` and `-`, made a valid name.
String extensionFieldName(String slug) => 'f_${slug.replaceAll('-', '_')}';

Map<String, Object?> _textField(String name, String label) => {
      'name': name,
      'doc': 'The value of the catalog field $label, as text. Empty when it '
          'has none.',
      'texts': {
        'label': label,
        'label_translations': <String, String>{},
        'help': '',
        'help_translations': <String, String>{},
        'emoji': '',
      },
      'required': false,
      'order': null,
      'group': '',
      'sensitive': false,
      'advanced': false,
      'kind': {
        'axt.StringField': {
          'default': '',
          'min_length': null,
          'max_length': null,
          'pattern': null,
          'multiline': false,
          'preferred_length': null,
          'placeholder': '',
          'example': '',
        },
      },
    };

/// The type of the extension for this catalog's Fields: one text field
/// per Field of [extensionFields], its version the number of them, so a
/// Field added gives a new version whose new field has a default.
TypeDescription catFieldsDescription(CatalogStore store) {
  final defs = extensionFields(store);
  return TypeDescription.fromJson({
    'name': 'cat_fields',
    'doc': "The fields of its own that a cat(a)log catalog keeps about a cat.",
    'texts': {
      'label': 'cat(a)log fields',
      'label_translations': {'de': 'cat(a)log-Felder'},
      'help': 'Fields the keepers made for their own work.',
      'help_translations': {
        'de': 'Felder, die die Halter für ihre Arbeit angelegt haben.',
      },
      'emoji': '🐈',
    },
    'required': false,
    'order': null,
    'group': '',
    'sensitive': false,
    'advanced': false,
    'kind': {
      'axt.ObjectField': {
        'name': catFieldsType,
        'groups': <Object?>[],
        'version': defs.isEmpty ? 1 : defs.length,
        'title': '',
        'fields': [
          for (final def in defs)
            _textField(extensionFieldName(def.slug), def.name),
        ],
      },
    },
  });
}

/// The value of a Cat Field as it may leave the catalog: null when it has
/// none, or when it is private and private values stay home.
String? _shared(
    CatalogStore store, String catId, String key, bool includePrivate) {
  if (!includePrivate && store.isFieldPrivate(catId, key)) return null;
  final value = store.current(catId, key);
  return value == null || value.isEmpty ? null : value;
}

/// The Cat [catId] as the value of an `axt.example.v1.Pet` (cat-1032).
///
/// Private values are left out unless [includePrivate], the share's
/// "Share private data" switch. [withFields] adds the catalog's other
/// Fields as the extension [catFieldsType].
Map<String, Object?> petValue(
  CatalogStore store,
  String catId, {
  required bool includePrivate,
  bool withFields = false,
}) {
  String? field(String slug) =>
      _shared(store, catId, Keys.userField(slug), includePrivate);
  final birth = PartialDate.parse(field('birthdate'));
  return {
    'name': store.current(catId, Keys.name) ?? '',
    'species': field('species') ?? '',
    'breed': field('breed') ?? '',
    'sex': switch (field('gender')) {
      'female' => 'FEMALE',
      'male' => 'MALE',
      _ => 'UNKNOWN',
    },
    'neutered': switch (field('neutered')) {
      'yes' => true,
      'no' => false,
      _ => null,
    },
    'birthday': birth == null
        ? null
        : {'year': birth.year, 'month': birth.month, 'day': birth.day},
    'microchip': field('chipid') ?? '',
    'notes': field('remarks') ?? '',
    'relations': [
      ...parentRelations(store, catId, includePrivate: includePrivate),
      ...locatedAtRelations(store, catId),
    ],
    'extensions': [
      if (withFields) catFieldsExtension(store, catId, includePrivate),
    ],
  };
}

/// The relations of kind `axt.parent` from the Pet of [catId] to the Pets
/// of its Mother and Father, with their `role` (cat-1045).
List<Map<String, Object?>> parentRelations(
  CatalogStore store,
  String catId, {
  required bool includePrivate,
}) =>
    [
      for (final role in const ['mother', 'father'])
        if (_shared(store, catId, Keys.userField(role), includePrivate)
            case final parent?)
          if (!store.isDeleted(store.resolveEntity(parent)))
            relationTo('parent:$catId:$role',
                kind: 'axt.parent',
                id: axtIdOf(store.resolveEntity(parent)),
                type: AxtTypes.pet,
                text:
                    store.current(store.resolveEntity(parent), Keys.name) ?? '',
                attributes: {'role': role}),
    ];

/// The extension [catFieldsType] of the Cat [catId], as an `axt.Extension`.
Map<String, Object?> catFieldsExtension(
    CatalogStore store, String catId, bool includePrivate) {
  final type = catFieldsDescription(store);
  final value = {
    for (final def in extensionFields(store))
      extensionFieldName(def.slug):
          _shared(store, catId, def.key, includePrivate) ?? '',
  };
  return {
    'name': catFieldsType,
    'data': AvroCodec(writer: type.schema).encodeSingleObject(value),
  };
}
