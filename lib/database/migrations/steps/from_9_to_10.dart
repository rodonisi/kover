import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/utils/epub_font_parser.dart';
import 'package:kover/utils/logging.dart';

Future<void> migrateFrom9To10(
  AppDatabase db,
  Migrator m,
  Schema10 schema,
) async {
  await db.transaction(() async {
    await m.createTable(schema.fonts);
    await _migrateLegacyPageFonts(db);
  });
}

@visibleForTesting
final pageBlobConverter = TypeConverter.jsonb<Map<String, dynamic>>(
  fromJson: (json) => json as Map<String, dynamic>,
);

/// Moves the font bytes embedded in pre-migration epub page blobs into the
/// fonts table and rewrites the blobs to only carry font face descriptors.
///
/// Legacy blobs embed their bytes as a `{family: [bytes]}` map whose order
/// matches the order of the `@font-face` sources declared in the stored
/// HTML, so faces and bytes are paired by index within each family. Blobs
/// that cannot be decoded are skipped; every decodable legacy blob is
/// rewritten to the new format, even when no face can be migrated, because
/// leaving the legacy map behind would break JSON decoding of the page at
/// read time.
Future<void> _migrateLegacyPageFonts(AppDatabase db) async {
  final chapterRows = await db
      .customSelect(
        'SELECT DISTINCT c.id AS id FROM chapters c '
        'INNER JOIN downloaded_pages dp ON c.id = dp.chapter_id '
        'WHERE c.format = ?',
        variables: [Variable.withString(Format.epub.name)],
      )
      .get();

  for (final chapterRow in chapterRows) {
    final id = chapterRow.read<int>('id');

    final pageRows = await db
        .customSelect(
          'SELECT page, data FROM downloaded_pages WHERE chapter_id = ?',
          variables: [Variable.withInt(id)],
        )
        .get();

    for (final pageRow in pageRows) {
      final pageNum = pageRow.read<int>('page');
      final rawData = pageRow.read<Uint8List>('data');

      try {
        final blob = pageBlobConverter.fromSql(rawData);
        final legacyFonts = blob['fonts'];
        if (legacyFonts is List) continue;

        final root = parseFragment(blob['root'] as String? ?? '');
        final faces = EpubFontParser.parse(root.querySelectorAll('style'));

        final consumedPerFamily = <String, int>{};
        for (final face in faces) {
          final familyBytes = legacyFonts is Map
              ? legacyFonts[face.family]
              : null;
          if (familyBytes is! List || familyBytes.isEmpty) continue;

          final index = consumedPerFamily.update(
            face.family,
            (count) => count + 1,
            ifAbsent: () => 0,
          );
          if (index >= familyBytes.length) continue;

          final data = Uint8List.fromList(
            base64Decode(familyBytes[index] as String),
          );
          await db.customStatement(
            'INSERT INTO fonts (family, weight, url, data) '
            'VALUES (?, ?, ?, ?) '
            'ON CONFLICT(url) DO UPDATE SET '
            'family = excluded.family, '
            'weight = excluded.weight, '
            'data = excluded.data',
            [face.family, face.weight, face.url, data],
          );
        }

        final updatedBlob = <String, dynamic>{
          'root': root.outerHtml,
          'fonts': [
            for (final face in faces)
              {
                'family': face.family,
                'weight': face.weight,
                'url': face.url,
              },
          ],
        };

        await db.customUpdate(
          'UPDATE downloaded_pages SET data = ? '
          'WHERE chapter_id = ? AND page = ?',
          variables: [
            Variable.withBlob(pageBlobConverter.toSql(updatedBlob)),
            Variable.withInt(id),
            Variable.withInt(pageNum),
          ],
        );

        log.info(
          'migrated legacy epub page fonts',
          attributes: {'chapter_id': id, 'page': pageNum},
        );
      } catch (e, stacktrace) {
        log.error(
          'failed to migrate fonts of downloaded epub page',
          error: e,
          stacktrace: stacktrace,
          attributes: {'chapter_id': id, 'page': pageNum},
        );
      }
    }
  }
}
