import 'package:avro/avro.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// Appointments and Vet Runs as AXT Appointments (cat-1033).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore store;
  late String mimi, tom, rex;

  setUp(() {
    store = CatalogStore.inMemory()..author = 'Anna';
    mimi = store.createCat('Mimi');
    tom = store.createCat('Tom');
    rex = store.createCat('Rex');
  });

  tearDown(() => store.close());

  Appointment draft(String entity, {({int hour, int minute})? time}) =>
      Appointment(
        id: '',
        entity: entity,
        date: DateTime(2026, 11, 24),
        time: time,
        title: 'Vaccination',
        notes: 'Bring the certificate.',
        alert: AppointmentAlert.hourBefore,
      );

  test('one appointment is one record related to its Pet', () {
    store.createAppointment(draft(mimi, time: (hour: 10, minute: 30)));
    final record = appointmentRecords(store, [mimi]).single;
    final value = record.value ?? const {};
    expect(value['title'], 'Vaccination');
    expect(value['all_day'], isFalse);
    expect(value['start'], containsPair('hour', 10));
    expect(value['start'], containsPair('zone', null));
    expect(value['reminders'], [
      {'months': 0, 'days': 0, 'millis': -3600000},
    ]);
    final relation = (value['relations'] as List).single as Map;
    final target = relation['target'] as Branch;
    expect((target.value as Map)['id'], axtIdOf(mimi));
    AvroCodec(writer: axtType(AxtTypes.appointment).schema)
        .encodeSingleObject(value);
  });

  test('a Vet Run is one record related to every shared Pet', () {
    store.createAppointments(draft(mimi), [mimi, tom, rex]);
    final records = appointmentRecords(store, [mimi, tom]);
    final value = records.single.value ?? const {};
    expect(value['all_day'], isTrue);
    expect(value['relations'], hasLength(2));
    expect(records.single.id, appointmentRecords(store, [tom]).single.id);
  });

  test('a cat without appointments sends none', () {
    expect(appointmentRecords(store, [mimi]), isEmpty);
  });

  test('the wall clock reads back', () {
    final t = DateTime(2026, 3, 29, 2, 30);
    expect(wallClockOf(floatingDateTime(t)), t);
    expect(wallClockOf({'year': 2026}), isNull);
    expect(wallClockOf('nonsense'), isNull);
  });
}
