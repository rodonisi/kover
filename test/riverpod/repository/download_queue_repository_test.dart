import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/riverpod/repository/download_queue_repository.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'download queues survive expiry cleanup and cold start',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final storage = StorageRepository(db: database);
      final repository = DownloadQueueRepository(storage: storage);

      await repository.writeQueue(1, {10, 20});

      final persisted = await database.storageDao.read(
        DownloadQueueRepository.storageKey,
      );
      expect(persisted, isNotNull);
      expect(persisted!.expireAt, isNull);

      await storage.deleteOutOfDate();

      final restarted = DownloadQueueRepository(
        storage: StorageRepository(db: database),
      );
      expect(await restarted.readQueues(), {
        1: {10, 20},
      });
    },
  );
}
