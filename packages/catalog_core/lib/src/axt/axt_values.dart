import 'package:avro/avro.dart';

import '../fields.dart';
import '../store.dart';
import 'axt_node.dart';
import 'cat_records.dart';

/// A floating `axt.DateTime`: the wall clock of wherever the keeper is,
/// without zone, offset and instant. cat(a)log stores its plans by the
/// wall clock alone, so it sends them that way (AXT `spec/time.md`).
Map<String, Object?> floatingDateTime(DateTime t) => {
      'year': t.year,
      'month': t.month,
      'day': t.day,
      'hour': t.hour,
      'minute': t.minute,
      'second': t.second,
      'millisecond': t.millisecond,
      'zone': null,
      'offset_seconds': null,
      'instant_ms': null,
    };

/// The wall clock of an `axt.DateTime` as a local [DateTime]; null for a
/// value that is not one.
DateTime? wallClockOf(Object? value) {
  if (value is! Map<String, Object?>) return null;
  final parts = [
    for (final name in const [
      'year',
      'month',
      'day',
      'hour',
      'minute',
      'second',
      'millisecond',
    ])
      value[name],
  ];
  final ints = parts.whereType<int>().toList();
  if (ints.length != parts.length) return null;
  final [y, mo, d, h, mi, s, ms] = ints;
  return DateTime(y, mo, d, h, mi, s, ms);
}

/// A relation of [kind] from the record that holds it to the record [id]
/// of [type], shown as [text] while that record is not at hand. [key]
/// makes its id, the same from file to file.
Map<String, Object?> relationTo(
  String key, {
  required String id,
  required String type,
  required String text,
  String kind = 'axt.related',
  DateTime? start,
  DateTime? end,
  Map<String, String> attributes = const {},
}) =>
    {
      'id': axtIdOf('relation:$key'),
      'kind': kind,
      'target': Branch('axt.RelationRecordTarget', {
        'id': id,
        'sender': null,
        'type': type,
        'text': text,
      }),
      'note': '',
      'start': start == null ? null : floatingDateTime(start),
      'end': end == null ? null : floatingDateTime(end),
      'attributes': attributes,
    };

/// A relation of kind `axt.related` from the record that holds it to the
/// Pet of the Cat [catId]. Its id is derived from [holder] and the Cat, so
/// it stays the same from file to file.
Map<String, Object?> relationToPet(
        CatalogStore store, String holder, String catId) =>
    relationTo('$holder:$catId',
        id: axtIdOf(catId),
        type: AxtTypes.pet,
        text: store.current(catId, Keys.name) ?? '');
