/// Local cleanup that failed after a registry removal was committed.
enum RemovalCleanupTarget { downloadQueues, serverStorage }

/// Warning describing cleanup work that could not be completed after removing
/// an account or server from the registry.
class const RemovalCleanupWarning({
  required final int serverInstanceId,
  required final Set<int> accountIds,
  required final RemovalCleanupTarget target,
  required final Object cause,
}) {
  @override
  String toString() =>
      'RemovalCleanupWarning(target: $target, serverInstanceId: $serverInstanceId, accountIds: $accountIds, cause: $cause)';
}
