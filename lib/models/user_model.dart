import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/database/app_database.dart';

part 'user_model.freezed.dart';
part 'user_model.g.dart';

@freezed
sealed class UserModel with _$UserModel {
  const factory UserModel({
    required int id,
    required String username,
  }) = _UserModel;

  factory UserModel.fromJson(Map<String, dynamic> json) =>
      _$UserModelFromJson(json);

  factory UserModel.fromUserDto(UserDto dto) {
    return UserModel(
      id: dto.id!,
      username: dto.username!,
    );
  }

  factory UserModel.fromDatabaseModel(User user) {
    return UserModel(
      id: user.id,
      username: user.username,
    );
  }
}
