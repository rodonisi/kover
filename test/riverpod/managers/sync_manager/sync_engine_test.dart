import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/managers/sync_manager/sync_engine.dart';

import '../../../utils/storage/memory_storage_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'close disposes client and leaves injected shared database open',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      await database.customSelect('SELECT 1').get();
      addTearDown(database.close);
      final engine = SyncEngine.fromCredentials(
        url: 'https://kavita.example',
        apiKey: 'secret',
        serverInstanceId: 1,
        userId: 1,
        database: database,
        baseStorage: MemoryStorageAdapter(),
      );

      await engine.close();
      expect(await database.customSelect('SELECT 1').get(), isNotEmpty);
      await engine.close();
    },
  );
}
