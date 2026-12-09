import 'dart:async';

import 'package:axt_protocol/axt_protocol.dart';

import '../store.dart';
import 'axt_node.dart';

/// How joining another device's AXT device set ended (cat-1047).
enum AxtJoinOutcome {
  /// This device is in the set now: other apps see one sender.
  joined,

  /// The other device's user declined, or its set does not take this one.
  rejected,

  /// The other device could not be reached.
  unreachable,
}

/// The short fingerprint of this device's AXT key for [store]'s catalog,
/// which the other device's user compares before taking it into the set.
Future<String> axtOwnFingerprint(CatalogStore store) async =>
    (await openAxtNode(store)).shortFingerprintOfOwnKey;

/// Whether [text] is an AXT join code, such as the desk shows to add a
/// phone to its set.
Future<bool> isAxtJoinCode(String text) async {
  try {
    final code = await QrPayload.parse(text);
    return code.join && code.local != null;
  } on Object {
    return false;
  }
}

/// Asks the device that shows the join code [text] to take this device of
/// [store]'s catalog into its AXT device set, and waits for its answer.
///
/// A join that was asked and not completed binds the key it was asked
/// with (AXT `spec/keys.md`, section 5.2): the catalog then takes a new AXT
/// key on this device. A device that was not reached keeps its key.
///
/// Throws [ArgumentError] for a text that is no join code and
/// [StateError] when this device is in a set already.
Future<AxtJoinOutcome> joinAxtSet(CatalogStore store, String text) async {
  final QrPayload code;
  try {
    code = await QrPayload.parse(text);
  } on Object {
    throw ArgumentError.value(text, 'text', 'not an AXT code');
  }
  final node = await openAxtNode(store);
  final AxtConnection connection;
  try {
    connection = await node.connectToCode(
      code,
      join: true,
      handlers: (
        onRecord: (_) async {},
        currentValue: (_, __) async => null,
      ),
    );
  } on StateError {
    rethrow;
  } on ArgumentError {
    rethrow;
  } on Object {
    return AxtJoinOutcome.unreachable;
  }
  final outcome = await connection.events
      .map<AxtJoinOutcome?>(
        (event) => switch (event) {
          Joined() => AxtJoinOutcome.joined,
          JoinRejected() || ConnectionEnded() => AxtJoinOutcome.rejected,
          _ => null,
        },
      )
      .firstWhere((o) => o != null, orElse: () => AxtJoinOutcome.rejected);
  await connection.close();
  if (outcome != AxtJoinOutcome.joined) store.renewAxtSeed();
  return outcome ?? AxtJoinOutcome.rejected;
}
