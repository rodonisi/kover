import 'dart:typed_data';

import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/utils/logging.dart';

class const VolumeSyncOperations({required final Openapi _client}) {
  /// Fetch volume metadata for [volumeId] from the server.
  Future<VolumeDto?> getVolume(int volumeId) async {
    final res = await _client.apiSeriesVolumeGet(volumeId: volumeId);

    if (!res.isSuccessful || res.body == null) {
      log.debug(
        'failed to fetch volume',
        attributes: {
          'volume_id': volumeId,
          'status_code': res.statusCode,
        },
      );
      return null;
    }

    return res.body;
  }

  /// Get cover for volume [volumeId]
  Future<Uint8List?> getVolumeCover(int volumeId) async {
    final res = await _client.apiImageVolumeCoverGet(
      volumeId: volumeId,
    );

    if (!res.isSuccessful || res.bodyBytes.isEmpty) {
      log.debug(
        'failed to download volume cover',
        attributes: {
          'volume_id': volumeId,
          'status_code': res.statusCode,
        },
      );
      return null;
    }

    return res.bodyBytes;
  }
}
