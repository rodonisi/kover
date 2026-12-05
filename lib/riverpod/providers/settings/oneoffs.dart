import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:hooks_riverpod/experimental/persist.dart';
import 'package:kover/riverpod/repository/storage_repository.dart';
import 'package:kover/utils/logging.dart';
import 'package:riverpod_annotation/experimental/json_persist.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'oneoffs.freezed.dart';
part 'oneoffs.g.dart';

@freezed
sealed class OneOffsState with _$OneOffsState {
  const OneOffsState._();

  const factory OneOffsState({
    @Default(false) bool monitoringOptOutPopupShown,
    @Default(false) bool showDownloadsClearedPopup,
    @Default(null) String? lastAppVersion,
    @Default(null) String? lastBuildNumber,
  }) = _OneOffsState;

  factory OneOffsState.fromJson(Map<String, Object?> json) =>
      _$OneOffsStateFromJson(json);
}

@riverpod
@JsonPersist()
class OneOffs extends _$OneOffs {
  @override
  Future<OneOffsState> build() async {
    await persist(
      ref.watch(storageProvider.future),
      options: const StorageOptions(cacheTime: StorageCacheTime.unsafe_forever),
    ).future;
    return state.value ?? const OneOffsState();
  }

  Future<void> setMonitoringOptOutPopupShown() async {
    final keepAlive = ref.keepAlive();
    try {
      final current = await future;
      if (current.monitoringOptOutPopupShown) return;

      state = .data(current.copyWith(monitoringOptOutPopupShown: true));
      log.info('set monitoring opt-out popup shown');
    } finally {
      keepAlive.close();
    }
  }

  Future<void> dismissDownloadsClearedPopup() async {
    final keepAlive = ref.keepAlive();
    try {
      final current = await future;
      if (!current.showDownloadsClearedPopup) return;

      state = .data(current.copyWith(showDownloadsClearedPopup: false));
      log.info('dismissed downloads cleared popup');
    } finally {
      keepAlive.close();
    }
  }

  Future<void> setLastAppVersion({
    required String version,
    required String buildNumber,
  }) async {
    final keepAlive = ref.keepAlive();
    try {
      final current = await future;

      if (current.lastAppVersion == version &&
          current.lastBuildNumber == buildNumber) {
        return;
      }

      state = .data(
        current.copyWith(lastAppVersion: version, lastBuildNumber: buildNumber),
      );
      log.info(
        'set last app version',
        attributes: {'version': version, 'build_number': buildNumber},
      );
    } finally {
      keepAlive.close();
    }
  }
}
