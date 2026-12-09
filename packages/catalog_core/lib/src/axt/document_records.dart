import 'package:axt_protocol/axt_protocol.dart';

import '../fields.dart';
import '../photo_privacy.dart';
import '../store.dart';
import 'axt_node.dart';
import 'axt_values.dart';
import 'cat_records.dart';

/// The largest photo a Document carries: AXT's message limit (16 MiB) less
/// room for the envelope and the record around it.
const maxDocumentPhoto = 16 * 1024 * 1024 - 64 * 1024;

/// The photos of the Cats [catIds] as AXT Documents related to their Pets
/// (cat-1036), without their metadata as every photo that leaves the
/// device. A photo too large for one message is left out and its hash
/// returned in `tooLarge`; a private one stays home unless
/// [includePrivate].
({List<OutgoingRecord> records, List<String> tooLarge}) documentRecords(
  CatalogStore store,
  Iterable<String> catIds, {
  required bool includePrivate,
}) {
  final type = axtType(AxtTypes.document);
  final records = <OutgoingRecord>[];
  final tooLarge = <String>[];
  for (final cat in {for (final id in catIds) store.resolveEntity(id)}) {
    final name = store.current(cat, Keys.name) ?? '';
    for (final hash in store.images(cat)) {
      if (!includePrivate && store.isFieldPrivate(cat, Keys.image(hash))) {
        continue;
      }
      final bytes = store.imageBytes(hash);
      if (bytes == null) continue;
      final clean = stripJpegMetadata(bytes);
      if (clean.length > maxDocumentPhoto) {
        tooLarge.add(hash);
        continue;
      }
      final id = 'photo:$cat:$hash';
      final added = store.fieldHistory(cat, Keys.image(hash)).lastOrNull;
      final day = added?.date.toLocal();
      records.add(OutgoingRecord(axtIdOf(id), type, {
        'title': name,
        'file_name': '$hash.jpg',
        'media_type': 'image/jpeg',
        'content': clean,
        'dated': day == null
            ? null
            : {'year': day.year, 'month': day.month, 'day': day.day},
        'notes': '',
        'relations': [relationToPet(store, id, cat)],
        'extensions': <Object?>[],
      }));
    }
  }
  return (records: records, tooLarge: tooLarge);
}
