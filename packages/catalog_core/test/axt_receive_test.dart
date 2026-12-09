import 'dart:typed_data';

import 'package:catalog_core/catalog_core.dart';
import 'package:image/image.dart' as img;
import 'package:test/test.dart';

/// Opening an AXT file: the preview, the keeper's choices and the apply
/// (cat-1038).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore sender, keeper;
  late String mimi;
  final today = DateTime(2026, 12, 7);

  setUp(() {
    sender = CatalogStore.inMemory()..author = 'Vet';
    keeper = CatalogStore.inMemory()..author = 'Anna';
    mimi = sender.createCat('Mimi');
    sender.append(mimi, 'f:chipid', '276 0981 0000 1234');
    sender.append(mimi, 'f:breed', 'Siamese');
    sender.append(mimi, 'f:weight', '3200', date: DateTime(2026, 9, 1));
  });

  tearDown(() {
    sender.close();
    keeper.close();
  });

  Future<Uint8List> fileFor(AppShare share) async {
    final node = await openAxtNode(sender);
    return (await writeShareFile(sender, node, share, today: today)).file;
  }

  Future<AppShare> shareTo(CatalogStore receiver, ShareKinds kinds) async {
    final node = await openAxtNode(receiver);
    final hex =
        node.publicKey.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return AppShare(
        receiver: hex, appName: 'Keeper', cats: [mimi], kinds: kinds);
  }

  Future<(ReceivePlan, ReceiveResult)> receive(Uint8List file,
      {void Function(ReceivePlan)? choose}) async {
    final node = await openAxtNode(keeper);
    final plan = await planReceive(keeper, node, await node.inspect(file));
    choose?.call(plan);
    final result = await applyReceive(keeper, node, plan, acceptSender: true);
    return (plan, result);
  }

  test('the preview keeps nothing and suggests a new Cat', () async {
    final share = await shareTo(keeper, const ShareKinds(measurements: true));
    final node = await openAxtNode(keeper);
    final plan = await planReceive(
        keeper, node, await node.inspect(await fileFor(share)));
    expect(plan.records, hasLength(2));
    expect(plan.petChoice.values.single, isNull);
    expect(plan.fieldChoice.values.single, 'fielddef:weight');
    expect(keeper.cats(), isEmpty);
    expect(keeper.knownApps(), isEmpty);
  });

  test('a received Pet becomes a Cat written by the sending app', () async {
    final share = await shareTo(keeper, const ShareKinds(measurements: true));
    final (plan, result) = await receive(await fileFor(share));
    expect(result.accepted, isTrue);
    expect(result.moment, isNotNull);
    final cat = keeper.cats().single;
    expect(cat.name, 'Mimi');
    expect(keeper.current(cat.id, 'f:breed'), 'Siamese');
    expect(keeper.fieldHistory(cat.id, 'f:breed').single.author, plan.author);
    expect(keeper.current(cat.id, 'f:weight'), '3200');
    expect(keeper.knownApps().values.single, plan.appName);
  });

  test('a second file updates instead of adding again', () async {
    final share = await shareTo(keeper, const ShareKinds(measurements: true));
    await receive(await fileFor(share));
    sender.append(mimi, 'f:breed', 'Thai');
    await receive(await fileFor(share));
    final cat = keeper.cats().single;
    expect(keeper.current(cat.id, 'f:breed'), 'Thai');
    expect(keeper.fieldHistory(cat.id, 'f:weight'), hasLength(1));
  });

  test('a Pet with a known Chip ID is matched to its Cat', () async {
    final own = keeper.createCat('Mimmi');
    keeper.append(own, 'f:chipid', '276098100001234');
    final share = await shareTo(keeper, const ShareKinds());
    final (plan, _) = await receive(await fileFor(share));
    expect(plan.petChoice.values.single, own);
    expect(keeper.cats(), hasLength(1));
    expect(keeper.current(own, Keys.name), 'Mimi');
  });

  test('a Pet taken off the share deletes the Cat made from it', () async {
    final tom = sender.createCat('Tom');
    var share = await shareTo(keeper, const ShareKinds());
    share = share.copyWith(cats: [mimi, tom]);
    await receive(await fileFor(share));
    expect(keeper.cats(), hasLength(2));
    await receive(await fileFor(share.copyWith(cats: [mimi])));
    expect(keeper.cats().single.name, 'Mimi');
  });

  test('a matched Cat only loses its link when withdrawn', () async {
    final own = keeper.createCat('Mimi');
    final share = await shareTo(keeper, const ShareKinds());
    await receive(await fileFor(share));
    await receive(await fileFor(share.copyWith(cats: [])));
    expect(keeper.cats().single.id, own);
  });

  test('a skipped Measurement writes nothing', () async {
    final share = await shareTo(keeper, const ShareKinds(measurements: true));
    final (_, result) = await receive(await fileFor(share),
        choose: (p) => p.fieldChoice.updateAll((k, v) => null));
    expect(result.skipped, hasLength(1));
    expect(keeper.cats().single.id, isNotEmpty);
    expect(keeper.fieldHistory(keeper.cats().single.id, 'f:weight'), isEmpty);
  });

  test('appointments, chores and photos come with their Pet', () async {
    sender.createAppointment(Appointment(
      id: '',
      entity: mimi,
      date: DateTime(2026, 12, 20),
      time: (hour: 9, minute: 15),
      title: 'Vaccination',
      notes: '',
      alert: AppointmentAlert.dayBefore,
    ));
    sender.createChore(Chore(
      id: '',
      entity: mimi,
      title: 'Drops',
      schedule: const ChoreSchedule.weekdays({DateTime.monday}),
      start: DateTime(2026, 12, 1),
    ));
    sender.addImage(mimi,
        Uint8List.fromList(img.encodeJpg(img.Image(width: 4, height: 4))));
    final share = await shareTo(keeper,
        const ShareKinds(appointments: true, tasks: true, photos: true));
    await receive(await fileFor(share));
    final cat = keeper.cats().single.id;
    final a = keeper.openAppointments().single;
    expect(a.entity, cat);
    expect(a.title, 'Vaccination');
    expect(a.time, (hour: 9, minute: 15));
    expect(a.alert, AppointmentAlert.dayBefore);
    final c = keeper.choresOf(cat).single;
    expect(c.title, 'Drops');
    expect(c.schedule.weekdays, {DateTime.monday});
    expect(keeper.images(cat), hasLength(1));
  });

  test('the dry run leaves a first contact a first contact', () async {
    final share = await shareTo(keeper, const ShareKinds());
    final file = await fileFor(share);
    final node = await openAxtNode(keeper);
    await planReceive(keeper, node, await node.inspect(file));
    expect((await node.inspect(file)).firstContact, isTrue);
  });

  test('later changes of related records arrive', () async {
    final a = sender.createAppointment(Appointment(
      id: '',
      entity: mimi,
      date: DateTime(2026, 12, 20),
      title: 'Vaccination',
      notes: '',
      alert: AppointmentAlert.none,
    ));
    final share = await shareTo(
        keeper, const ShareKinds(appointments: true, measurements: true));
    await receive(await fileFor(share));
    expect(keeper.axtKeys('catlog/taken/'), hasLength(3));
    sender.updateAppointmentGroup(a.copyWith(title: 'Check-up'));
    final entry = sender.fieldHistory(mimi, 'f:weight').single;
    sender.correctEntry(entry.seq, '3300');
    await receive(await fileFor(share));
    final cat = keeper.cats().single.id;
    expect(keeper.openAppointments().single.title, 'Check-up');
    expect(keeper.current(cat, 'f:weight'), '3300');
    expect(keeper.fieldHistory(cat, 'f:weight'), hasLength(1));
  });

  test('what the keeper removed does not come back', () async {
    final a = sender.createAppointment(Appointment(
      id: '',
      entity: mimi,
      date: DateTime(2026, 12, 20),
      title: 'Vaccination',
      notes: '',
      alert: AppointmentAlert.none,
    ));
    final share = await shareTo(keeper, const ShareKinds(appointments: true));
    await receive(await fileFor(share));
    keeper.deleteAppointment(keeper.openAppointments().single);
    sender.updateAppointmentGroup(a.copyWith(title: 'Check-up'));
    await receive(await fileFor(share));
    expect(keeper.openAppointments(), isEmpty);
  });

  test('a Cat the keeper wrote on stays when its Pet is withdrawn', () async {
    final share = await shareTo(keeper, const ShareKinds());
    await receive(await fileFor(share));
    final cat = keeper.cats().single.id;
    keeper.append(cat, 'f:remarks', 'Likes the window.');
    await receive(await fileFor(share.copyWith(cats: [])));
    expect(keeper.cats().single.id, cat);
  });

  test('a withdrawn Pet takes its values, appointments, chores and photos',
      () async {
    sender.createAppointment(Appointment(
      id: '',
      entity: mimi,
      date: DateTime(2026, 12, 20),
      title: 'Vaccination',
      notes: '',
      alert: AppointmentAlert.none,
    ));
    sender.createChore(Chore(
      id: '',
      entity: mimi,
      title: 'Drops',
      schedule: const ChoreSchedule.weekdays({DateTime.monday}),
      start: DateTime(2026, 12, 1),
    ));
    sender.addImage(mimi,
        Uint8List.fromList(img.encodeJpg(img.Image(width: 4, height: 4))));
    final share = await shareTo(
        keeper,
        const ShareKinds(
            appointments: true, tasks: true, photos: true, measurements: true));
    await receive(await fileFor(share));
    final cat = keeper.cats().single.id;
    expect(keeper.current(cat, 'f:weight'), '3200');

    await receive(await fileFor(share.copyWith(cats: [])));
    expect(keeper.current(cat, 'f:weight'), isNull);
    expect(keeper.openAppointments(), isEmpty);
    expect(keeper.choresOf(cat).every((c) => c.ended), isTrue);
    expect(keeper.images(cat), isEmpty);
  });

  test('birthday and neutered come as the Pet says', () async {
    sender.append(mimi, 'f:birthdate', '2024-05-17');
    sender.append(mimi, 'f:neutered', 'yes');
    sender.append(mimi, 'f:remarks', 'Shy');
    final share = await shareTo(keeper, const ShareKinds());
    await receive(await fileFor(share));
    final cat = keeper.cats().single.id;
    expect(keeper.current(cat, 'f:birthdate'), '2024-05-17');
    expect(keeper.current(cat, 'f:neutered'), 'yes');
    expect(keeper.current(cat, 'f:remarks'), 'Shy');
  });

  test('RRULEs become chore schedules where a chore can follow them', () {
    expect(scheduleOfRrule('FREQ=DAILY')?.repeat, ChoreRepeat.daily);
    expect(scheduleOfRrule('FREQ=DAILY;INTERVAL=3')?.every, 3);
    expect(scheduleOfRrule('FREQ=WEEKLY;BYDAY=MO,FR')?.weekdays,
        {DateTime.monday, DateTime.friday});
    expect(scheduleOfRrule('FREQ=MONTHLY;INTERVAL=6'), isNotNull);
    expect(scheduleOfRrule('FREQ=YEARLY'), isNotNull);
    expect(scheduleOfRrule('FREQ=DAILY;COUNT=3'), isNull);
    expect(scheduleOfRrule('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO'), isNull);
    expect(scheduleOfRrule('FREQ=WEEKLY;BYDAY=XX'), isNull);
    expect(scheduleOfRrule('FREQ=HOURLY'), isNull);
    expect(scheduleOfRrule('nonsense'), isNull);
  });
}
