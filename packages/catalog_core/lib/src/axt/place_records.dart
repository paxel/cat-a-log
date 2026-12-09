import 'package:axt_protocol/axt_protocol.dart';

import '../fields.dart';
import '../store.dart';
import 'axt_node.dart';
import 'axt_values.dart';
import 'cat_records.dart';

/// A Clowder value as it may leave the catalog: null when it has none, or
/// when it is private and private values stay home.
String? _shared(
    CatalogStore store, String clowder, String key, bool includePrivate) {
  if (!includePrivate && store.isFieldPrivate(clowder, key)) return null;
  final value = store.current(clowder, key)?.trim();
  return value == null || value.isEmpty ? null : value;
}

String? _field(
        CatalogStore store, String clowder, String slug, bool includePrivate) =>
    _shared(store, clowder, Keys.userField(slug), includePrivate);

/// The AXT record id of the Person responsible for [clowder].
String personIdOf(String clowder) => axtIdOf('responsible:$clowder');

/// The Clowder [clowder] as the value of an `axt.example.v1.Place`
/// (cat-1044). Its responsible person goes as a Person of its own,
/// related to it, and takes the phone and the email along; without one
/// they stay on the Place.
Map<String, Object?> placeValue(
  CatalogStore store,
  String clowder, {
  required bool includePrivate,
}) {
  String? field(String slug) => _field(store, clowder, slug, includePrivate);
  final responsible = field('responsible');
  final address = field('address');
  final phone = field('phone');
  final email = field('email');
  final position = field('position') == null
      ? null
      : CatalogStore.parsePosition(
          store.current(clowder, CatalogStore.positionKey));
  return {
    'name': store.current(clowder, Keys.name) ?? '',
    'address': address == null
        ? null
        : {
            'street': address,
            'postal_code': '',
            'locality': '',
            'region': '',
            'country': '',
          },
    'phones': [
      if (responsible == null && phone != null) {'label': '', 'number': phone},
    ],
    'emails': [
      if (responsible == null && email != null) {'label': '', 'address': email},
    ],
    'website': '',
    'position': switch (position) {
      (final lat, final lon) => {'latitude': lat, 'longitude': lon},
      null => null,
    },
    'geo': '',
    'notes': field('remarks') ?? '',
    'relations': [
      if (responsible != null)
        relationTo('responsible:$clowder',
            id: personIdOf(clowder), type: AxtTypes.person, text: responsible),
    ],
    'extensions': <Object?>[],
  };
}

/// The responsible person of [clowder] as the value of an
/// `axt.example.v1.Person`, or null when the Clowder names none.
Map<String, Object?>? responsiblePersonValue(
  CatalogStore store,
  String clowder, {
  required bool includePrivate,
}) {
  String? field(String slug) => _field(store, clowder, slug, includePrivate);
  final name = field('responsible');
  if (name == null) return null;
  final phone = field('phone');
  final email = field('email');
  return {
    'display_name': name,
    'prefix': '',
    'given_name': '',
    'middle_name': '',
    'family_name': '',
    'suffix': '',
    'birthday': null,
    'phones': [
      if (phone != null) {'label': '', 'number': phone},
    ],
    'emails': [
      if (email != null) {'label': '', 'address': email},
    ],
    'addresses': <Object?>[],
    'notes': '',
    'relations': <Object?>[],
    'extensions': <Object?>[],
  };
}

/// One stay of a Cat in a Clowder: from the Move in to the Move out, the
/// latter null while it lives there.
typedef Stay = ({String clowder, DateTime start, DateTime? end, String key});

/// The stays of the Cat [cat] in Clowders, oldest first, from its Moves.
List<Stay> staysOf(CatalogStore store, String cat) {
  final stays = <Stay>[];
  ({String clowder, DateTime start, String key})? open;
  for (final e in store.fieldHistory(cat, Keys.clowder).reversed) {
    final value = switch (e.value) {
      final v? => store.resolveEntity(v),
      null => null,
    };
    if (value == open?.clowder) continue;
    if (open case final o?) {
      stays.add((clowder: o.clowder, start: o.start, end: e.date, key: o.key));
    }
    open = value == null
        ? null
        : (clowder: value, start: e.date, key: '${e.device}:${e.dseq}');
  }
  if (open case final o?) {
    stays.add((clowder: o.clowder, start: o.start, end: null, key: o.key));
  }
  return [
    for (final s in stays)
      if (!store.isDeleted(s.clowder)) s,
  ];
}

/// The keeper's calendar day of [t]: Moves are stored in UTC.
DateTime _day(DateTime t) {
  final local = t.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// The relations of kind `axt.located_at` from the Pet of [cat] to the
/// Places of its Clowders, one per stay (cat-1046).
List<Map<String, Object?>> locatedAtRelations(CatalogStore store, String cat) =>
    [
      for (final s in staysOf(store, cat))
        relationTo('stay:$cat:${s.key}',
            kind: 'axt.located_at',
            id: axtIdOf(s.clowder),
            type: AxtTypes.place,
            text: store.current(s.clowder, Keys.name) ?? '',
            start: _day(s.start),
            end: switch (s.end) {
              final end? => _day(end),
              null => null,
            }),
    ];

/// The Places of the Clowders the Cats [cats] lived in, with their
/// responsible persons (cat-1044).
List<OutgoingRecord> placeRecords(
  CatalogStore store,
  Iterable<String> cats, {
  required bool includePrivate,
}) {
  final clowders = <String>{
    for (final cat in cats)
      for (final s in staysOf(store, cat)) s.clowder,
  };
  return [
    for (final clowder in clowders) ...[
      OutgoingRecord(axtIdOf(clowder), axtType(AxtTypes.place),
          placeValue(store, clowder, includePrivate: includePrivate)),
      if (responsiblePersonValue(store, clowder, includePrivate: includePrivate)
          case final person?)
        OutgoingRecord(personIdOf(clowder), axtType(AxtTypes.person), person),
    ],
  ];
}
