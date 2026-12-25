import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:kover/models/credential_model.dart';

part 'credentials_state.freezed.dart';
part 'credentials_state.g.dart';

@freezed
sealed class CredentialsState with _$CredentialsState {
  const factory CredentialsState({
    @Default({}) Map<int, CredentialModel> credentials,
  }) = _CredentialsState;

  factory CredentialsState.fromJson(Map<String, dynamic> json) =>
      _$CredentialsStateFromJson(json);
}
