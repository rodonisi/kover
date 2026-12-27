import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:kover/utils/logging.dart';

import 'storage_adapter.dart';

StorageAdapter createStorageAdapter({String? baseDir}) => WebStorageAdapter();

@JS('indexedDB')
external _IDBFactory? get _indexedDB;

@JS('IDBKeyRange')
extension type _IDBKeyRange._(JSObject _) implements JSObject {
  external static _IDBKeyRange bound(
    JSAny? lower,
    JSAny? upper, [
    bool lowerOpen,
    bool upperOpen,
  ]);
}

extension type _DOMException._(JSObject _) implements JSObject {
  external String get name;
}

extension type _IDBFactory._(JSObject _) implements JSObject {
  external _IDBOpenDBRequest open(String name, int version);
}

extension type _IDBRequest<T extends JSAny?>._(JSObject _) implements JSObject {
  external T get result;
  external _DOMException? get error;
  external set onsuccess(JSFunction? value);
  external set onerror(JSFunction? value);
}

extension type _IDBOpenDBRequest._(JSObject _)
    implements _IDBRequest<_IDBDatabase> {
  external set onupgradeneeded(JSFunction? value);
}

extension type _IDBDatabase._(JSObject _) implements JSObject {
  external _IDBObjectStore createObjectStore(String name);
  external _IDBTransaction transaction(JSAny storeNames, String mode);
  external set onclose(JSFunction? value);
}

extension type _IDBTransaction._(JSObject _) implements JSObject {
  external _DOMException? get error;
  external _IDBObjectStore objectStore(String name);
  external set oncomplete(JSFunction? value);
  external set onabort(JSFunction? value);
}

extension type _IDBObjectStore._(JSObject _) implements JSObject {
  external _IDBRequest<JSNumber> count(JSAny query);
  external _IDBRequest<JSAny?> get(JSAny query);
  external _IDBRequest<JSAny?> put(JSAny value, JSAny key);
  external _IDBRequest<JSAny?> delete(JSAny query);
  external _IDBRequest<JSAny?> clear();
}

/// IndexedDB-backed [StorageAdapter] for Web (`dart2js` and `dart2wasm`).
class WebStorageAdapter() implements StorageAdapter {
  static const _dbName = 'kover_storage';
  static const _dbVersion = 1;
  static const _storeName = 'files';

  Future<_IDBDatabase>? _db;

  @override
  Future<String?> resolveFilePath(String key) async => null;

  @override
  Future<bool> exists(String key) async {
    try {
      final count = await _tx(
        'readonly',
        (_, store) => _awaitReq(store.count(key.toJS)),
      );
      return count.toDartInt > 0;
    } on Object catch (e) {
      log.warning(
        'failed to check web storage entry',
        attributes: {'key': key, 'error': e},
      );
      return false;
    }
  }

  @override
  Future<Uint8List?> readBytes(String key) async =>
      (await _getJsBytes(key))?.toDart;

  @override
  Future<void> writeBytes(String key, Uint8List bytes) => bytes.isEmpty
      ? delete(key)
      : _write((store) => store.put(bytes.toJS, key.toJS));

  @override
  Future<void> writeStream(String key, Stream<List<int>> chunks) async {
    final builder = BytesBuilder();
    await for (final chunk in chunks) {
      builder.add(chunk);
    }
    await writeBytes(key, builder.takeBytes());
  }

  @override
  Future<void> delete(String key) => _write((store) => store.delete(key.toJS));

  @override
  Future<void> deletePrefix(String prefix) async {
    if (prefix.isEmpty) return;
    await _write((store) => store.delete(_prefixRange(prefix)));
  }

  @override
  Future<void> clear() => _write((store) => store.clear());

  @override
  Future<int> totalSizeBytes({String? prefix}) async => 0;

  Future<JSUint8Array?> _getJsBytes(String key) async {
    try {
      final raw = await _tx(
        'readonly',
        (_, store) => _awaitReq(store.get(key.toJS)),
      );
      return raw != null && raw.isA<JSUint8Array>()
          ? raw as JSUint8Array
          : null;
    } on Object catch (e) {
      log.warning(
        'failed to read web storage entry',
        attributes: {'key': key, 'error': e},
      );
      return null;
    }
  }

  Future<_IDBDatabase> _openDb() {
    final factory = _indexedDB;
    if (factory == null) throw StateError('IndexedDB unavailable');
    final completer = Completer<_IDBDatabase>();
    late final Future<_IDBDatabase> future;
    final req = factory.open(_dbName, _dbVersion);
    req.onupgradeneeded = ((JSObject _) {
      req.result.createObjectStore(_storeName);
    }).toJS;
    req.onsuccess = ((JSObject _) {
      final db = req.result;
      db.onclose = ((JSObject _) {
        if (identical(_db, future)) _db = null;
      }).toJS;
      completer.complete(db);
    }).toJS;
    req.onerror = ((JSObject _) {
      if (identical(_db, future)) _db = null;
      completer.completeError(_idbError(req.error, 'open'));
    }).toJS;
    return future = completer.future;
  }

  Future<T> _tx<T>(
    String mode,
    Future<T> Function(_IDBTransaction tx, _IDBObjectStore store) action,
  ) async {
    final db = await (_db ??= _openDb());
    final tx = db.transaction(_storeName.toJS, mode);
    return action(tx, tx.objectStore(_storeName));
  }

  Future<void> _write(void Function(_IDBObjectStore store) action) =>
      _tx('readwrite', (tx, store) {
        action(store);
        final done = Completer<void>();
        tx.oncomplete = ((JSObject _) => done.complete()).toJS;
        tx.onabort = ((JSObject _) => done.completeError(
          _idbError(tx.error, 'abort'),
        )).toJS;
        return done.future;
      });

  static Future<T> _awaitReq<T extends JSAny?>(_IDBRequest<T> req) {
    final completer = Completer<T>();
    req.onsuccess = ((JSObject _) => completer.complete(req.result)).toJS;
    req.onerror = ((JSObject _) => completer.completeError(
      _idbError(req.error, 'request'),
    )).toJS;
    return completer.future;
  }

  static _IDBKeyRange _prefixRange(String prefix) =>
      _IDBKeyRange.bound('$prefix/'.toJS, '${prefix}0'.toJS, false, true);

  static StateError _idbError(_DOMException? err, String action) =>
      StateError('IndexedDB $action failed (${err?.name ?? 'unknown'})');
}
