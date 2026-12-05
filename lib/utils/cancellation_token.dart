class CancellationException implements Exception {
  @override
  String toString() => 'Operation was cancelled.';
}

class CancellationToken {
  bool _isCancelled = false;
  Set<void Function()>? _listeners;

  bool get isCancelled => _isCancelled;

  /// Registers [listener] for cancellation and returns an unregister callback.
  void Function() onCancel(void Function() listener) {
    if (_isCancelled) {
      listener();
      return _noop;
    }
    void entry() => listener();
    (_listeners ??= {}).add(entry);
    return () => _listeners?.remove(entry);
  }

  void throwIfCancelled() {
    if (_isCancelled) {
      throw CancellationException();
    }
  }

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final listeners = _listeners;
    _listeners = null;
    if (listeners != null) {
      for (final listener in listeners) {
        listener();
      }
    }
  }

  static void _noop() {}
}
