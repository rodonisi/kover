import 'package:freezed_annotation/freezed_annotation.dart';

part 'library_entity.freezed.dart';

@freezed
sealed class LibraryEntity with _$LibraryEntity {
  factory chapter({required int chapterId}) = ChapterEntity;
  factory volume({required int volumeId}) = VolumeEntity;
  factory series({required int seriesId}) = SeriesEntity;
  factory readingList({required int readingListId}) = ReadingListEntity;
  factory collection({required int collectionId}) = CollectionEntity;
}
