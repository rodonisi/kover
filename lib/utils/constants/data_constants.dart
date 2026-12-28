sealed class DataConstants {
  /// Chapter min number denoting a single chapter volume, aka a book
  static const double singleVolumeChapterMinNumber = -100000;

  /// Volume max number denoting a special volume
  static const double specialVolumeNumber = 100000;

  /// Whether a volume with [minNumber] and [maxNumber] is a regular volume.
  /// Loose-leaf (single chapter) and special volumes are hidden from the
  /// volume lists, matching the Kavita web UI.
  static bool isVisibleVolume({
    required double minNumber,
    required double maxNumber,
  }) {
    return minNumber > singleVolumeChapterMinNumber &&
        maxNumber < specialVolumeNumber;
  }

  /// Number of days since last reading activity for a series to appear on deck
  static const int onDeckProgressDays = 30;

  /// Number of days since a chapter was added for a series to appear on deck
  static const int onDeckUpdateDays = 7;

  /// The key used to store server settings in the database
  static const String serverSettingsKey = 'server_settings';
}
