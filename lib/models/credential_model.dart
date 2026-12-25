import 'package:freezed_annotation/freezed_annotation.dart';

part 'credential_model.freezed.dart';
part 'credential_model.g.dart';

@freezed
sealed class CredentialModel with _$CredentialModel {
  const factory CredentialModel({
    required String url,
    required String apiKey,
    @Default({}) Map<String, String> customHeaders,
    @Default(false) bool ignoreCertificateValidation,
  }) = _CredentialModel;

  factory CredentialModel.fromJson(Map<String, dynamic> json) =>
      _$CredentialModelFromJson(json);
}
