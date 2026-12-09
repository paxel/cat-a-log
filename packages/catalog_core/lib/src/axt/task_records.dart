import 'package:axt_protocol/axt_protocol.dart';

import '../chores.dart';
import '../store.dart';
import 'axt_node.dart';
import 'axt_values.dart';
import 'cat_records.dart';

const _byDay = {
  DateTime.monday: 'MO',
  DateTime.tuesday: 'TU',
  DateTime.wednesday: 'WE',
  DateTime.thursday: 'TH',
  DateTime.friday: 'FR',
  DateTime.saturday: 'SA',
  DateTime.sunday: 'SU',
};

/// A chore's schedule as an RFC 5545 RRULE without its `RRULE:` prefix;
/// null for a one-time chore.
String? rruleOf(ChoreSchedule s) => switch (s.repeat) {
      ChoreRepeat.once => null,
      ChoreRepeat.daily => 'FREQ=DAILY',
      ChoreRepeat.weekdays => 'FREQ=WEEKLY;BYDAY='
            '${[
          for (final d in s.weekdays.toList()..sort()) _byDay[d] ?? ''
        ].where((d) => d.isNotEmpty).join(',')}',
      ChoreRepeat.everyDays => switch (s.unit) {
          ChoreUnit.days =>
            s.every == 1 ? 'FREQ=DAILY' : 'FREQ=DAILY;INTERVAL=${s.every}',
          ChoreUnit.weeks => 'FREQ=WEEKLY;INTERVAL=${s.every}',
          ChoreUnit.months => 'FREQ=MONTHLY;INTERVAL=${s.every}',
          ChoreUnit.years => 'FREQ=YEARLY;INTERVAL=${s.every}',
        },
    };

/// The chores of the Cats [catIds] as AXT Tasks related to their Pets
/// (cat-1035): `due` is the next due day, `repeat` the schedule, `done`
/// whether the occurrence of [today] is ticked. Ticks do not travel, and
/// an ended chore is not sent.
List<OutgoingRecord> taskRecords(
    CatalogStore store, Iterable<String> catIds, DateTime today) {
  final type = axtType(AxtTypes.task);
  final day = dayOf(today);
  return [
    for (final cat in {for (final id in catIds) store.resolveEntity(id)})
      for (final chore in store.choresOf(cat))
        OutgoingRecord(
          axtIdOf('chore:${chore.id}'),
          type,
          taskValue(store, chore, store.choreTicks(chore), day),
        ),
  ];
}

/// One chore as the value of an `axt.example.v1.Task`.
Map<String, Object?> taskValue(CatalogStore store, Chore chore,
    Map<DateTime, DateTime> ticks, DateTime today) {
  final due = nextDue(chore, ticks, today) ??
      (chore.once ? chore.due : null) ??
      dayOf(chore.start);
  final time = chore.time;
  final done = chore.once ? ticks.isNotEmpty : ticks.containsKey(today);
  return {
    'title': chore.title,
    'notes': '',
    'due': floatingDateTime(DateTime(
        due.year, due.month, due.day, time?.hour ?? 0, time?.minute ?? 0)),
    'due_all_day': time == null,
    'repeat': rruleOf(chore.schedule),
    'done': done,
    'done_at': null,
    'priority': 'NONE',
    'relations': [relationToPet(store, 'chore:${chore.id}', chore.entity)],
    'extensions': <Object?>[],
  };
}
