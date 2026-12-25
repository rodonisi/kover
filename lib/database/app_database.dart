import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:kover/database/converters/int_list_converter.dart';
import 'package:kover/database/converters/string_list_converter.dart';
import 'package:kover/database/dao/annotation_dao.dart';
import 'package:kover/database/dao/book_dao.dart';
import 'package:kover/database/dao/bookmark_dao.dart';
import 'package:kover/database/dao/chapters_dao.dart';
import 'package:kover/database/dao/collections_dao.dart';
import 'package:kover/database/dao/download_dao.dart';
import 'package:kover/database/dao/libraries_dao.dart';
import 'package:kover/database/dao/reader_dao.dart';
import 'package:kover/database/dao/reading_lists_dao.dart';
import 'package:kover/database/dao/riverpod_dao.dart';
import 'package:kover/database/dao/series_dao.dart';
import 'package:kover/database/dao/series_metadata_dao.dart';
import 'package:kover/database/dao/server_fonts_dao.dart';
import 'package:kover/database/dao/user_settings_dao.dart';
import 'package:kover/database/dao/users_dao.dart';
import 'package:kover/database/dao/smart_filters_dao.dart';
import 'package:kover/database/dao/storage_dao.dart';
import 'package:kover/database/dao/volumes_dao.dart';
import 'package:kover/database/migrations/migration.dart';
import 'package:kover/database/tables/annotations.dart';
import 'package:kover/database/tables/book_info.dart';
import 'package:kover/database/tables/bookmarks.dart';
import 'package:kover/database/tables/chapter_covers.dart';
import 'package:kover/database/tables/chapter_genres.dart';
import 'package:kover/database/tables/chapter_people_roles.dart';
import 'package:kover/database/tables/chapter_tags.dart';
import 'package:kover/database/tables/chapters.dart';
import 'package:kover/database/tables/collection_covers.dart';
import 'package:kover/database/tables/collection_series.dart';
import 'package:kover/database/tables/collections.dart';
import 'package:kover/database/tables/dashboard.dart';
import 'package:kover/database/tables/download.dart';
import 'package:kover/database/tables/genres.dart';
import 'package:kover/database/tables/highlight_slots.dart';
import 'package:kover/database/tables/libraries.dart';
import 'package:kover/database/tables/on_deck_removal.dart';
import 'package:kover/database/tables/people.dart';
import 'package:kover/database/tables/progress.dart';
import 'package:kover/database/tables/reading_lists.dart';
import 'package:kover/database/tables/riverpod_storage.dart';
import 'package:kover/database/tables/series_covers.dart';
import 'package:kover/database/tables/series_genres.dart';
import 'package:kover/database/tables/series_people_roles.dart';
import 'package:kover/database/tables/series_tags.dart';
import 'package:kover/database/tables/smart_filter_person.dart';
import 'package:kover/database/tables/smart_filter_reading_list.dart';
import 'package:kover/database/tables/smart_filter_series.dart';
import 'package:kover/database/tables/tags.dart';
import 'package:kover/database/tables/user_chapters.dart';
import 'package:kover/database/tables/user_collections.dart';
import 'package:kover/database/tables/user_libraries.dart';
import 'package:kover/database/tables/user_reading_lists.dart';
import 'package:kover/database/tables/user_series.dart';
import 'package:kover/database/tables/users.dart';
import 'package:kover/database/tables/series.dart';
import 'package:kover/database/tables/series_metadata.dart';
import 'package:kover/database/tables/server_fonts.dart';
import 'package:kover/database/tables/user_settings.dart';
import 'package:kover/database/tables/sidenav.dart';
import 'package:kover/database/tables/smart_filters.dart';
import 'package:kover/database/tables/volume_covers.dart';
import 'package:kover/database/tables/volumes.dart';
import 'package:kover/database/tables/want_to_read.dart';
import 'package:kover/models/enums/age_rating.dart';
import 'package:kover/models/enums/dashboard_stream_type.dart';
import 'package:kover/models/enums/filter_type.dart';
import 'package:kover/models/enums/font_provider.dart';
import 'package:kover/models/enums/format.dart';
import 'package:kover/models/enums/library_type.dart';
import 'package:kover/models/enums/person_role.dart';
import 'package:kover/models/enums/publication_status.dart';
import 'package:kover/models/enums/sidenav_stream_type.dart';
import 'package:kover/utils/logging.dart';
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    RiverpodStorage,
    Users,
    Libraries,
    UserLibraries,
    Series,
    UserSeries,
    Collections,
    UserCollections,
    ReadingLists,
    UserReadingLists,
    SeriesMetadata,
    SeriesCovers,
    People,
    Genres,
    Tags,
    SeriesPeopleRoles,
    SeriesGenres,
    SeriesTags,
    Volumes,
    VolumeCovers,
    Chapters,
    UserChapters,
    ChapterCovers,
    ChapterPeopleRoles,
    ChapterGenres,
    ChapterTags,
    ReadingProgress,
    BookChaptersTable,
    WantToRead,
    Bookmarks,
    Annotations,
    HighlightSlots,
    DownloadedPages,
    UserSettings,
    CollectionSeries,
    CollectionCovers,
    ReadingListsChapters,
    ReadingListCovers,
    Sidenav,
    Dashboard,
    OnDeckRemoval,
    SmartFilters,
    SmartFilterSeries,
    SmartFilterReadingList,
    SmartFilterPerson,
    ServerFonts,
  ],
  daos: [
    StorageDao,
    UsersDao,
    LibrariesDao,
    SeriesDao,
    SeriesMetadataDao,
    VolumesDao,
    ChaptersDao,
    ReaderDao,
    BookDao,
    BookmarkDao,
    AnnotationDao,
    DownloadDao,
    RiverpodDao,
    UserSettingsDao,
    CollectionsDao,
    ReadingListsDao,
    SmartFiltersDao,
    ServerFontsDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  static const dbName = 'kover_db';

  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 19;

  /// Clear all synced content and user-owned state from the database. Does
  /// not clear saved [Users] rows, credentials, or settings.
  Future<void> clearDb() {
    log.info('clearing database');
    return transaction(() async {
      await delete(userLibraries).go();
      await delete(userSeries).go();
      await delete(userCollections).go();
      await delete(userReadingLists).go();
      await delete(libraries).go();
      await delete(chapters).go();
      await delete(volumes).go();
      await delete(series).go();
      await delete(seriesMetadata).go();
      await delete(wantToRead).go();
      await delete(bookmarks).go();
      await delete(annotations).go();
      await delete(readingProgress).go();
      await delete(bookChaptersTable).go();
      await delete(people).go();
      await delete(seriesPeopleRoles).go();
      await delete(chapterPeopleRoles).go();
      await delete(genres).go();
      await delete(seriesGenres).go();
      await delete(chapterGenres).go();
      await delete(tags).go();
      await delete(seriesTags).go();
      await delete(chapterTags).go();
      await delete(collections).go();
      await delete(collectionSeries).go();
      await delete(readingLists).go();
      await delete(readingListsChapters).go();
      await delete(onDeckRemoval).go();
      await delete(serverFonts).go();
      await delete(smartFilters).go();
      await delete(smartFilterSeries).go();
      await delete(smartFilterReadingList).go();
      await delete(smartFilterPerson).go();
      await delete(userSettings).go();
      await delete(sidenav).go();
      await delete(dashboard).go();
      await delete(highlightSlots).go();

      await clearDownloads();
      await clearCovers();
    });
  }

  Future<void> clearDownloads() {
    log.info('clearing downloads from database');
    return transaction(() async {
      await delete(downloadedPages).go();
    });
  }

  Future<void> clearCovers() {
    log.info('clearing covers from database');
    return transaction(() async {
      await delete(chapterCovers).go();
      await delete(volumeCovers).go();
      await delete(seriesCovers).go();
      await delete(collectionCovers).go();
      await delete(readingListCovers).go();
    });
  }

  Future<void> vacuum() async {
    await customStatement('VACUUM');
    await customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    log.info('reclaimed database space');
  }

  @override
  MigrationStrategy get migration => appDatabaseMigration(this);

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: dbName,
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
        shareAcrossIsolates: true,
      ),
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );
  }
}
