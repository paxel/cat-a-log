import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:axt_protocol/axt_protocol.dart';
import 'package:catalog_core/catalog_core.dart';
import 'package:test/test.dart';

/// A person's phone and desk as one AXT device set (cat-1047).
void main() {
  setUpAll(useSystemSqlite);

  CatalogStore newStore() {
    final store = CatalogStore.inMemory()..author = 'Anna';
    addTearDown(store.close);
    return store;
  }

  /// The member's side: listens with a join code on the loopback address
  /// and answers the first join with [accept].
  Future<(AxtListener, String)> member(
    CatalogStore store, {
    required bool accept,
  }) async {
    final node = await openAxtNode(store);
    final listener = await node.listen(
      address: InternetAddress.loopbackIPv4,
      join: true,
      handlers: (
        onRecord: (_) async {},
        currentValue: (_, __) async => null,
      ),
    );
    addTearDown(listener.close);
    listener.connections.listen((connection) {
      connection.events.listen((event) {
        if (event is JoinRequested) {
          unawaited(accept ? connection.acceptJoin() : connection.rejectJoin());
        }
      });
    });
    return (listener, await listener.code.text());
  }

  Future<String> senderOf(CatalogStore store) async {
    final cat = store.createCat('Mimi');
    final written = await writeExportFile(
      store,
      await openAxtNode(store),
      [cat],
      kinds: const ShareKinds(),
      includePrivate: false,
      today: DateTime(2026, 12, 7),
    );
    final reader = newStore();
    final preview = await (await openAxtNode(reader)).inspect(written.file);
    return preview.sender;
  }

  test('a phone that joins the desk sends as the desk', () async {
    final desk = newStore();
    final phone = newStore();
    final (_, code) = await member(desk, accept: true);
    expect(await isAxtJoinCode(code), isTrue);
    final seed = Uint8List.fromList(phone.axtSeed);

    expect(await joinAxtSet(phone, code), AxtJoinOutcome.joined);
    expect(phone.axtSeed, seed);
    expect(await senderOf(phone), await senderOf(desk));
  });

  test('a declined join gives the phone a new key', () async {
    final desk = newStore();
    final phone = newStore();
    final (_, code) = await member(desk, accept: false);
    final seed = Uint8List.fromList(phone.axtSeed);

    expect(await joinAxtSet(phone, code), AxtJoinOutcome.rejected);
    expect(phone.axtSeed, isNot(seed));
    expect(await senderOf(phone), isNot(await senderOf(desk)));
  });

  test('a desk that is not reached leaves the key alone', () async {
    final desk = newStore();
    final phone = newStore();
    final (listener, code) = await member(desk, accept: true);
    await listener.close();
    final seed = Uint8List.fromList(phone.axtSeed);

    expect(await joinAxtSet(phone, code), AxtJoinOutcome.unreachable);
    expect(phone.axtSeed, seed);
  });

  test('a code that is no join code is told apart', () async {
    final phone = newStore();
    expect(await isAxtJoinCode('not a code'), isFalse);
    expect(() => joinAxtSet(phone, 'not a code'), throwsArgumentError);
  });

  test('the own fingerprint is the one the desk is asked about', () async {
    final phone = newStore();
    expect(
      await axtOwnFingerprint(phone),
      (await openAxtNode(phone)).shortFingerprintOfOwnKey,
    );
  });
}
