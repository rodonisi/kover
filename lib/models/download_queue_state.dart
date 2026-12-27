import 'package:freezed_annotation/freezed_annotation.dart';

part 'download_queue_state.freezed.dart';
part 'download_queue_state.g.dart';

Map<int, Set<int>> _downloadQueuesFromJson(Map<String, dynamic>? json) {
  if (json == null) return const {};
  final result = <int, Set<int>>{};
  for (final entry in json.entries) {
    final accountId = int.tryParse(entry.key);
    final raw = entry.value;
    if (accountId == null || raw is! List) continue;
    final queue = <int>{
      for (final value in raw)
        if (value is num) value.toInt(),
    };
    if (queue.isNotEmpty) result[accountId] = queue;
  }
  return result;
}

Map<String, dynamic> _downloadQueuesToJson(Map<int, Set<int>> queues) => {
  for (final entry in queues.entries)
    if (entry.value.isNotEmpty) '${entry.key}': entry.value.toList(),
};

@freezed
sealed class DownloadManagerState with _$DownloadManagerState {
  const DownloadManagerState._();

  const factory DownloadManagerState({
    @JsonKey(
      fromJson: _downloadQueuesFromJson,
      toJson: _downloadQueuesToJson,
    )
    @Default(<int, Set<int>>{})
    Map<int, Set<int>> queues,
    int? activeAccountId,
  }) = _DownloadManagerState;

  factory DownloadManagerState.fromJson(Map<String, dynamic> json) =>
      _$DownloadManagerStateFromJson(json);

  /// Queue for [accountId], or an empty set when absent.
  Set<int> queueFor(int? accountId) =>
      accountId == null ? const <int>{} : (queues[accountId] ?? const <int>{});

  /// Queue of the currently active account.
  Set<int> get downloadQueue => queueFor(activeAccountId);
}
