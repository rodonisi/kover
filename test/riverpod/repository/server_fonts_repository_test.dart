import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kover/database/app_database.dart';
import 'package:kover/models/enums/font_provider.dart';
import 'package:kover/riverpod/repository/server_fonts_repository.dart';
import 'package:kover/sync/font_sync_operations.dart';
import 'package:kover/utils/storage/storage_adapter.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import '../../utils/storage/memory_storage_adapter.dart';
import 'server_fonts_repository_test.mocks.dart';

@GenerateNiceMocks([MockSpec<FontSyncOperations>()])
void main() {
  late AppDatabase database;
  late MemoryStorageAdapter storage;
  late MockFontSyncOperations client;
  late ServerFontsRepository repository;

  ServerFontsCompanion companion(
    int id, {
    String name = 'Inter',
    FontProvider provider = .user,
  }) {
    return ServerFontsCompanion(
      id: Value(id),
      family: const Value('Inter'),
      name: Value(name),
      provider: Value(provider),
      fileName: Value('inter-$id.ttf'),
    );
  }

  void stubFonts({
    List<int> ids = const [7, 8],
    bool Function(int id)? shouldFail,
  }) {
    when(client.getServerFonts()).thenAnswer(
      (_) async => [
        for (final id in ids) companion(id),
      ],
    );
    when(client.getServerFontBytes(any)).thenAnswer((inv) async {
      final id = inv.positionalArguments.first as int;
      if (shouldFail?.call(id) ?? false) return null;
      return (bytes: Uint8List.fromList([id, 1, 2]), mimeType: 'font/ttf');
    });
  }

  setUp(() {
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    storage = MemoryStorageAdapter();
    client = MockFontSyncOperations();
    repository = ServerFontsRepository(
      db: database,
      storage: storage,
      client: client,
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('saves and loads server font bytes', () async {
    stubFonts();

    await repository.refreshServerFonts();

    expect(
      await storage.readBytes(StorageAdapter.serverFontKey(7)),
      [7, 1, 2],
    );
    expect(await repository.getBytesByFamily('Inter'), [
      Uint8List.fromList([7, 1, 2]),
      Uint8List.fromList([8, 1, 2]),
    ]);
  });

  test('heals missing server font faces online', () async {
    stubFonts();
    await repository.refreshServerFonts();
    await storage.delete(StorageAdapter.serverFontKey(8));

    final loaded = await repository.getBytesByFamily('Inter');

    expect(loaded, [
      Uint8List.fromList([7, 1, 2]),
      Uint8List.fromList([8, 1, 2]),
    ]);
    expect(
      await storage.readBytes(StorageAdapter.serverFontKey(8)),
      [8, 1, 2],
    );
  });

  test(
    'skips missing faces offline without fetching or deleting rows',
    () async {
      stubFonts();
      await repository.refreshServerFonts();
      await storage.delete(StorageAdapter.serverFontKey(8));
      clearInteractions(client);
      final loaded = await repository.getBytesByFamily(
        'Inter',
        allowFetch: false,
      );

      expect(loaded, [
        Uint8List.fromList([7, 1, 2]),
      ]);
      verifyNever(client.getServerFontBytes(any));
      expect(await database.serverFontsDao.getAllIds(), [7, 8]);
    },
  );

  test('returns no faces offline when none are cached', () async {
    stubFonts();
    await repository.refreshServerFonts();
    await storage.delete(StorageAdapter.serverFontKey(7));
    await storage.delete(StorageAdapter.serverFontKey(8));
    clearInteractions(client);
    expect(
      await repository.getBytesByFamily('Inter', allowFetch: false),
      isEmpty,
    );
    verifyNever(client.getServerFontBytes(any));
    expect(await database.serverFontsDao.getAllIds(), [7, 8]);
  });

  test('throws offline without deleting missing font rows', () async {
    var offline = false;
    stubFonts(shouldFail: (_) => offline);
    await repository.refreshServerFonts();
    await storage.writeBytes(StorageAdapter.serverFontKey(8), Uint8List(0));
    offline = true;

    await expectLater(repository.getBytesByFamily('Inter'), throwsStateError);
    expect(await database.serverFontsDao.getAllIds(), [7, 8]);
  });

  test('refresh skips failed font faces and heals missing files', () async {
    var failBold = true;
    stubFonts(shouldFail: (id) => failBold && id == 8);

    await repository.refreshServerFonts();
    expect(await database.serverFontsDao.getAllIds(), [7]);

    failBold = false;
    await repository.refreshServerFonts();
    expect(await database.serverFontsDao.getAllIds(), [7, 8]);

    await storage.writeBytes(StorageAdapter.serverFontKey(7), Uint8List(0));
    await storage.delete(StorageAdapter.serverFontKey(8));

    await repository.refreshServerFonts();
    expect(
      await storage.readBytes(StorageAdapter.serverFontKey(7)),
      [7, 1, 2],
    );
    expect(
      await storage.readBytes(StorageAdapter.serverFontKey(8)),
      [8, 1, 2],
    );
  });

  test('unlinks removed server font files on refresh', () async {
    stubFonts(ids: const [7, 8]);
    await repository.refreshServerFonts();
    expect(await storage.exists(StorageAdapter.serverFontKey(8)), isTrue);

    stubFonts(ids: const [7]);
    await repository.refreshServerFonts();

    expect(await database.serverFontsDao.getAllIds(), [7]);
    expect(await storage.exists(StorageAdapter.serverFontKey(7)), isTrue);
    expect(await storage.exists(StorageAdapter.serverFontKey(8)), isFalse);
  });

  test('skips non-user fonts and prunes legacy non-user rows', () async {
    await database.serverFontsDao.upsert([
      companion(1, provider: .system).copyWith(
        path: Value(StorageAdapter.serverFontKey(1)),
      ),
    ]);
    await storage.writeBytes(
      StorageAdapter.serverFontKey(1),
      Uint8List.fromList([1, 2, 3]),
    );
    when(client.getServerFonts()).thenAnswer(
      (_) async => [
        companion(1, provider: .system),
        companion(2, provider: .unknown),
        companion(3, provider: .system),
        companion(7),
      ],
    );
    when(client.getServerFontBytes(any)).thenAnswer((inv) async {
      final id = inv.positionalArguments.first as int;
      return (bytes: Uint8List.fromList([id, 1, 2]), mimeType: 'font/ttf');
    });

    await repository.refreshServerFonts();

    verifyNever(client.getServerFontBytes(1));
    verifyNever(client.getServerFontBytes(2));
    verifyNever(client.getServerFontBytes(3));
    verify(client.getServerFontBytes(7)).called(1);
    expect(await database.serverFontsDao.getAllIds(), [7]);
    expect(await storage.exists(StorageAdapter.serverFontKey(1)), isFalse);
    expect(await storage.exists(StorageAdapter.serverFontKey(7)), isTrue);
  });
}
