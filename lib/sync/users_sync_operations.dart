import 'dart:io';

import 'package:kover/api/openapi.swagger.dart';
import 'package:kover/models/auth_exceptions.dart';

class const UsersSyncOperations({required final Openapi _client}) {
  /// Fetch the account belonging to the current API key.
  Future<UserDto> getAccount() async {
    final res = await _client.apiAccountGet();
    if (res.statusCode == HttpStatus.unauthorized ||
        res.statusCode == HttpStatus.forbidden) {
      throw InvalidCredentialsException();
    }
    if (!res.isSuccessful || res.body == null) {
      throw switch (res.error) {
        final Exception error => error,
        final error => Exception('Failed to authenticate: $error'),
      };
    }
    return res.body!;
  }
}
