import 'package:freezed_annotation/freezed_annotation.dart';

part 'legacy_credentials_state.freezed.dart';
part 'legacy_credentials_state.g.dart';

/// Secure storage keys used by the legacy single-server auth implementation.
const legacyCredentialsStorageKey = 'credentials';
const legacyCurrentUserStorageKey = 'CurrentUser';
const legacySelectedUserStorageKey = 'selected_user';
const legacyUserCredentialsStorageKey = 'user_credentials';

@freezed
sealed class LegacyCredentialsState with _$LegacyCredentialsState {
  const factory LegacyCredentialsState({
    String? url,
    String? apiKey,
    @Default(false) bool ignoreCertificateValidation,
    @Default({}) Map<String, String> customHeaders,
    @Default(false) bool seeded,
  }) = _LegacyCredentialsState;

  factory LegacyCredentialsState.fromJson(Map<String, dynamic> json) =>
      _$LegacyCredentialsStateFromJson(json);
}
