import 'package:axt_protocol/axt_protocol.dart';

import '../appointments.dart';
import '../store.dart';
import 'axt_node.dart';
import 'axt_values.dart';
import 'cat_records.dart';

/// The Appointments of the Cats [catIds] as AXT Appointments (cat-1033).
///
/// A Vet Run is one record, related to the Pet of each of its Cats that
/// is shared; an appointment of a Clowder waits for AXT's place type.
/// Finished appointments go too: they are the cat's history.
List<OutgoingRecord> appointmentRecords(
    CatalogStore store, Iterable<String> catIds) {
  final shared = {for (final id in catIds) store.resolveEntity(id)};
  final runs = <String, List<Appointment>>{};
  for (final cat in shared) {
    for (final a in store.appointmentsOf(cat, includeDone: true)) {
      (runs[a.group ?? a.id] ??= []).add(a);
    }
  }
  final type = axtType(AxtTypes.appointment);
  return [
    for (final MapEntry(key: run, value: members) in runs.entries)
      if (members.firstOrNull case final first?)
        OutgoingRecord(
          axtIdOf('appointment:$run'),
          type,
          appointmentValue(store, run, first, [
            for (final m in members) m.entity,
          ]),
        ),
  ];
}

/// One appointment, or one Vet Run of the Cats [cats], as the value of an
/// `axt.example.v1.Appointment`.
Map<String, Object?> appointmentValue(
    CatalogStore store, String run, Appointment a, List<String> cats) {
  final time = a.time;
  return {
    'title': a.title,
    'start': floatingDateTime(a.start),
    'end': null,
    'all_day': time == null,
    'location': '',
    'notes': a.notes,
    'reminders': [
      ...switch (a.alert) {
        AppointmentAlert.dayBefore => [
            {'months': 0, 'days': -1, 'millis': 0},
          ],
        AppointmentAlert.hourBefore => [
            {'months': 0, 'days': 0, 'millis': -3600000},
          ],
        AppointmentAlert.none => const <Map<String, Object?>>[],
      },
    ],
    'relations': [
      for (final cat in {...cats})
        relationToPet(store, 'appointment:$run', cat),
    ],
    'extensions': <Object?>[],
  };
}
