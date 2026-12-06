import 'package:axt_protocol/axt_protocol.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// App Shares and the files written for them (cat-1037).
void main() {
  setUpAll(useSystemSqlite);

  late CatalogStore store, other;
  late String mimi, tom;

  setUp(() {
    store = CatalogStore.inMemory()..author = 'Anna';
    other = CatalogStore.inMemory()..author = 'Vet';
    mimi = store.createCat('Mimi');
    tom = store.createCat('Tom');
    store.append(mimi, 'f:weight', '3200', date: DateTime(2026, 9, 1));
  });

  tearDown(() {
    store.close();
    other.close();
  });

  test('a share is kept, read back and removed', () {
    const share = AppShare(
      receiver: 'ab',
      appName: 'Vet app',
      cats: ['cat:1'],
      kinds: ShareKinds(measurements: true),
      includePrivate: true,
    );
    store.saveAppShare(share);
    final back = store.appShare('ab');
    expect(back?.appName, 'Vet app');
    expect(back?.cats, ['cat:1']);
    expect(back?.kinds.measurements, isTrue);
    expect(back?.kinds.photos, isFalse);
    expect(back?.includePrivate, isTrue);
    expect(store.appShares(), hasLength(1));
    store.removeAppShare('ab');
    expect(store.appShares(), isEmpty);
    expect(AppShare.fromJson('not json'), isNull);
    expect(AppShare.fromJson('[]'), isNull);
  });

  test('known apps are remembered by key', () {
    store.rememberApp('ab', 'Old Brain Fix');
    expect(store.knownApps(), {'ab': 'Old Brain Fix'});
  });

  test('a blocked app is remembered until unblocked', () {
    store.blockApp('ab', 'Spam app');
    expect(store.isAppBlocked('ab'), isTrue);
    expect(store.blockedApps(), {'ab': 'Spam app'});
    store.unblockApp('ab');
    expect(store.isAppBlocked('ab'), isFalse);
  });

  test('keys are read from hexadecimal text', () {
    expect(keyBytes('00' * 32), hasLength(32));
    expect(keyBytes('zz' * 32), isNull);
    expect(keyBytes('00'), isNull);
  });

  test('the ticked kinds decide what goes with a Pet', () {
    final bare = shareRecords(store, [mimi],
        kinds: const ShareKinds(),
        includePrivate: false,
        today: DateTime(2026, 12, 7));
    expect(bare.records, hasLength(1));
    final more = shareRecords(store, [mimi],
        kinds: const ShareKinds(measurements: true, fields: true),
        includePrivate: false,
        today: DateTime(2026, 12, 7));
    expect(more.records, hasLength(2));
    expect(more.records.first.withLinks, isTrue);
  });

  test('a cat taken off a share is withdrawn from the app', () async {
    final sender = await openAxtNode(store);
    final receiver = await openAxtNode(other);
    final key = receiver.publicKey
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    var share = AppShare(receiver: key, appName: 'Vet', cats: [mimi, tom]);
    final held = <String, Map<String, Object?>?>{};
    Future<List<RecordChange>> read(AppShare share) async {
      final written = await writeShareFile(store, sender, share,
          today: DateTime(2026, 12, 7));
      final changes = <RecordChange>[];
      await receiver.apply(await receiver.inspect(written.file),
          acceptSender: true,
          onRecord: (c) async {
            changes.add(c);
            held[c.id] = c.value;
          },
          currentValue: (s, id) async => held[id]);
      return changes;
    }

    expect(await read(share), hasLength(2));
    share = share.copyWith(cats: [mimi]);
    final second = await read(share);
    expect(second.single.id, axtIdOf(tom));
    expect(second.single.outcome, Outcome.withdrawn);
  });

  test('an export has no receiver', () async {
    final sender = await openAxtNode(store);
    final receiver = await openAxtNode(other);
    final written = await writeExportFile(store, sender, [mimi],
        kinds: const ShareKinds(),
        includePrivate: false,
        today: DateTime(2026, 12, 7));
    final preview = await receiver.inspect(written.file);
    expect(preview.fitting, {AxtTypes.pet: 1});
  });

  test('a share to something that is not a key is refused', () {
    final node = openAxtNode(store);
    expect(
        node.then((n) => writeShareFile(
            store, n, const AppShare(receiver: 'x', appName: ''),
            today: DateTime(2026))),
        throwsArgumentError);
  });
}
