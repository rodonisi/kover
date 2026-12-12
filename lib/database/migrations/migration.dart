import 'package:drift/drift.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/database/app_database.steps.dart';
import 'package:kover/database/migrations/steps/from_10_to_11.dart';
import 'package:kover/database/migrations/steps/from_11_to_12.dart';
import 'package:kover/database/migrations/steps/from_12_to_13.dart';
import 'package:kover/database/migrations/steps/from_13_to_14.dart';
import 'package:kover/database/migrations/steps/from_14_to_15.dart';
import 'package:kover/database/migrations/steps/from_15_to_16.dart';
import 'package:kover/database/migrations/steps/from_16_to_17.dart';
import 'package:kover/database/migrations/steps/from_17_to_18.dart';
import 'package:kover/database/migrations/steps/from_18_to_19.dart';
import 'package:kover/database/migrations/steps/from_1_to_2.dart';
import 'package:kover/database/migrations/steps/from_2_to_3.dart';
import 'package:kover/database/migrations/steps/from_3_to_4.dart';
import 'package:kover/database/migrations/steps/from_4_to_5.dart';
import 'package:kover/database/migrations/steps/from_5_to_6.dart';
import 'package:kover/database/migrations/steps/from_6_to_7.dart';
import 'package:kover/database/migrations/steps/from_7_to_8.dart';
import 'package:kover/database/migrations/steps/from_8_to_9.dart';
import 'package:kover/database/migrations/steps/from_9_to_10.dart';

MigrationStrategy appDatabaseMigration(AppDatabase db) => MigrationStrategy(
  onUpgrade: stepByStep(
    from1To2: (m, schema) => migrateFrom1To2(db, m, schema),
    from2To3: (m, schema) => migrateFrom2To3(db, m, schema),
    from3To4: (m, schema) => migrateFrom3To4(db, m, schema),
    from4To5: (m, schema) => migrateFrom4To5(db, m, schema),
    from5To6: (m, schema) => migrateFrom5To6(db, m, schema),
    from6To7: (m, schema) => migrateFrom6To7(db, m, schema),
    from7To8: (m, schema) => migrateFrom7To8(db, m, schema),
    from8To9: (m, schema) => migrateFrom8To9(db, m, schema),
    from9To10: (m, schema) => migrateFrom9To10(db, m, schema),
    from10To11: (m, schema) => migrateFrom10To11(db, m, schema),
    from11To12: (m, schema) => migrateFrom11To12(db, m, schema),
    from12To13: (m, schema) => migrateFrom12To13(db, m, schema),
    from13To14: (m, schema) => migrateFrom13To14(db, m, schema),
    from14To15: (m, schema) => migrateFrom14To15(db, m, schema),
    from15To16: (m, schema) => migrateFrom15To16(db, m, schema),
    from16To17: (m, schema) => migrateFrom16To17(db, m, schema),
    from17To18: (m, schema) => migrateFrom17To18(db, m, schema),
    from18To19: (m, schema) => migrateFrom18To19(db, m, schema),
  ),
  beforeOpen: (details) async {
    await db.customStatement('PRAGMA foreign_keys = ON;');
    await db.customStatement('PRAGMA journal_mode = WAL;');
  },
);
