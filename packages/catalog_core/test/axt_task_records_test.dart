import 'package:avro/avro.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// Chores as AXT Tasks (cat-1035).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore store;
  late String mimi;
  final today = DateTime(2026, 12, 7);

  setUp(() {
    store = CatalogStore.inMemory()..author = 'Anna';
    mimi = store.createCat('Mimi');
  });

  tearDown(() => store.close());

  Chore chore(ChoreSchedule schedule,
          {DateTime? due, ({int hour, int minute})? time}) =>
      store.createChore(Chore(
        id: '',
        entity: mimi,
        title: 'Drops',
        schedule: schedule,
        start: DateTime(2026, 12, 1),
        time: time,
        due: due,
      ));

  test('schedules become RRULEs', () {
    expect(rruleOf(const ChoreSchedule.daily()), 'FREQ=DAILY');
    expect(rruleOf(const ChoreSchedule.everyDays(1)), 'FREQ=DAILY');
    expect(rruleOf(const ChoreSchedule.everyDays(3)), 'FREQ=DAILY;INTERVAL=3');
    expect(rruleOf(const ChoreSchedule.every(2, ChoreUnit.weeks)),
        'FREQ=WEEKLY;INTERVAL=2');
    expect(rruleOf(const ChoreSchedule.every(1, ChoreUnit.years)),
        'FREQ=YEARLY;INTERVAL=1');
    expect(rruleOf(const ChoreSchedule.every(6, ChoreUnit.months)),
        'FREQ=MONTHLY;INTERVAL=6');
    expect(
        rruleOf(
            const ChoreSchedule.weekdays({DateTime.friday, DateTime.monday})),
        'FREQ=WEEKLY;BYDAY=MO,FR');
    expect(rruleOf(const ChoreSchedule.once()), isNull);
  });

  test('a daily chore is a repeating Task due today, done when ticked', () {
    final c = chore(const ChoreSchedule.daily(), time: (hour: 8, minute: 0));
    var value = taskRecords(store, [mimi], today).single.value ?? const {};
    expect(value['title'], 'Drops');
    expect(value['repeat'], 'FREQ=DAILY');
    expect(value['due_all_day'], isFalse);
    expect(wallClockOf(value['due']), DateTime(2026, 12, 7, 8));
    expect(value['done'], isFalse);
    expect(value['relations'], hasLength(1));
    AvroCodec(writer: axtType(AxtTypes.task).schema).encodeSingleObject(value);
    store.tickChore(c, today, doneOn: today);
    value = taskRecords(store, [mimi], today).single.value ?? const {};
    expect(value['done'], isTrue);
  });

  test('a one-time chore is due on its day and does not repeat', () {
    chore(const ChoreSchedule.once(), due: DateTime(2026, 12, 24));
    final value = taskRecords(store, [mimi], today).single.value ?? const {};
    expect(value['repeat'], isNull);
    expect(value['due_all_day'], isTrue);
    expect(wallClockOf(value['due']), DateTime(2026, 12, 24));
  });

  test('an ended chore is not sent', () {
    final c = chore(const ChoreSchedule.daily());
    store.updateChore(c.copyWith(ended: true));
    expect(taskRecords(store, [mimi], today), isEmpty);
  });
}
