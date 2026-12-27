/// Thrown when an operation targets a server that is not in the registry.
class const ServerNotFoundException() implements Exception {
  @override
  String toString() => 'Server not found';
}

/// Thrown when an operation targets an account that is not in the registry.
class const AccountNotFoundException() implements Exception {
  @override
  String toString() => 'Account not found';
}

/// Thrown when a validated API key belongs to a different remote user.
class const AccountMismatchException() implements Exception {
  @override
  String toString() => 'API key belongs to a different account';
}

/// Thrown when a server with the same normalized URL already exists.
class const ServerUrlAlreadyExistsException() implements Exception {
  @override
  String toString() => 'A server with this URL already exists';
}

/// Thrown when the persisted server registry cannot be decoded.
class const CorruptServerRegistryException(final Object cause)
    implements Exception {
  @override
  String toString() => 'Corrupt server registry: $cause';
}
