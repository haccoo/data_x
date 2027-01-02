part of 'data_x.dart';

// ---- query stages ------------------------------------------------------------------
//
// A query moves through stages, carried in its second type argument:
//   query() ─► [one index condition] ─► filter* ─► sortBy ─► get / getFirst / count / watch / deleteAll
// Each stage type is a subtype of the later ones, so a method of a later stage
// is available earlier too, but never the other way round. `includeX()` keeps
// the stage. `getById` / `getByIds` / `watchById` exist only right after `query()`.

/// Stage after `sortBy`: only terminal methods (and includes) remain.
abstract final class QAfterSort {}

/// Stage after `filter`: more filters, `sortBy`, terminal methods.
abstract final class QAfterFilter implements QAfterSort {}

/// Stage after an index condition: `reversed`, filters, sorting, terminal methods.
abstract final class QAfterWhere implements QAfterFilter {}

/// Stage right after `query()`: index conditions, `getById`, `getByIds`, `watchById`, everything else.
abstract final class QStart implements QAfterWhere {}

/// Typed entities with secondary indexes and queries.
///
/// Reads start with [query]. Writes return the stored entities: an `int` id of
/// `0` is assigned on put and the returned copy carries it. The generated
/// extension of each entity adds `update(id, change)`, `delete(id)` and
/// `deleteAll([ids])` with the entity's id type. Inside `write()` / `writeSync()` every method joins
/// that transaction.
final class EntityTable<T>._(final $DataX _db, final EntitySchema<T> schema, final Map<String, int> _indexIds) {
  String get name => schema.name;

  int _indexId(String name) => _indexIds[name] ?? (throw ArgumentError('data_x: no index "$name" on ${schema.name}'));

  T _decode(Uint8List key, Uint8List value) => schema.decode(schema.idKind.decode(key), RecordReader.of(value));

  /// (engine index id, definition) of every index, in schema order.
  late final List<(int, IndexDef<T>)> _indexList = [for (final d in schema.indexes) (_indexId(d.name), d)];

  /// Writes the record of [entity] for a batch.
  void _encodeInto(T entity, BytesWriter w) {
    final rw = RecordWriter(w);
    schema.encode(entity, rw);
    rw.end();
  }

  /// Writes the index entries of [entity] for a batch; returns how many.
  int _indexKeysInto(T entity, BytesWriter w) {
    var n = 0;
    for (final (id, def) in _indexList) {
      for (final k in def.keys(entity)) {
        w
          ..u8(id)
          ..u16(k.length)
          ..bytes(k);
        n++;
      }
    }
    if (n > 0xffff) throw ArgumentError('data_x: more than 65535 index keys in one ${schema.name}');
    return n;
  }

  /// Cached entities of this table when reads may use them right now (see
  /// [$DataX._cacheFor]), else null.
  _Entries? _cache() => _db._cacheFor(name, immutable: schema.immutable);

  /// The entity stored under primary key [key] with record [value]: the cached
  /// instance when there is one, else decoded (and cached).
  T _decodeCached(_Entries? cache, Uint8List key, Uint8List value) {
    if (cache == null) return _decode(key, value);
    final id = schema.idKind.decode(key);
    final hit = cache.lookup(id);
    if (!identical(hit, _miss)) return hit as T;
    final e = schema.decode(id, RecordReader.of(value));
    cache.put(id, e);
    return e;
  }

  /// Starts a query over the whole table.
  Query<T, QStart> query() => Query._(this);

  // ---- writes ---------------------------------------------------------------------

  (OpBatch, List<int> autoSlots, _ChangeSet) _puts(List<T> entities) {
    final b = OpBatch();
    final auto = <int>[];
    final changes = _ChangeSet();
    final kind = schema.idKind;
    final encode = _encodeInto;
    final indexKeys = _indexKeysInto;
    for (var i = 0; i < entities.length; i++) {
      final e = entities[i];
      final id = schema.getId(e);
      if (kind == .int_) {
        id as int;
        if (id == 0) {
          auto.add(i);
          b.putWith(name, null, e, encode, indexKeys);
          changes.autoId(name, i); // one op per entity: op i
          continue;
        }
        if (id < 0) throw ArgumentError.value(id, 'id', 'ids must be positive (0 = assign)');
        b.putIntWith(name, id, e, encode, indexKeys);
      } else {
        b.putWith(name, kind.encode(id), e, encode, indexKeys);
      }
      changes.add(name, id);
    }
    return (b, auto, changes);
  }

  List<T> _stored(List<T> entities, List<int> auto, Uint8List results) {
    if (auto.isEmpty) return entities;
    final out = List.of(entities, growable: false);
    for (final i in auto) {
      out[i] = schema.withId(entities[i], opResult(results, i));
    }
    return out;
  }

  /// Inserts or replaces [entity]; returns it as stored (with its assigned id).
  T putSync(T entity) => putAllSync([entity]).first;

  Future<T> put(T entity) async => (await putAll([entity])).first;

  /// Puts every entity in one transaction; returns them as stored. A unique
  /// index violation rejects the whole batch.
  List<T> putAllSync(Iterable<T> entities) {
    final list = entities.toList(growable: false);
    if (list.isEmpty) return const [];
    final (batch, auto, changes) = _puts(list);
    return _stored(list, auto, _db._writeBatchSync(batch, changes));
  }

  Future<List<T>> putAll(Iterable<T> entities) async {
    final list = entities.toList(growable: false);
    if (list.isEmpty) return const [];
    final (batch, auto, changes) = _puts(list);
    return _stored(list, auto, await _db._writeBatch(batch, changes));
  }

  /// Puts [entity] unless a record with its id exists; returns whether it was
  /// stored. Checking and writing are one transaction, so of several calls with
  /// the same id at the same time exactly one returns true. The entity needs an
  /// id (`0` asks for a new one, which is never taken).
  bool putIfAbsentSync(T entity) {
    _checkHasId(entity);
    return _db.writeSync(() => _putIfAbsent(entity));
  }

  Future<bool> putIfAbsent(T entity) async {
    _checkHasId(entity);
    return _db.write(() => _putIfAbsent(entity));
  }

  void _checkHasId(T entity) {
    if (schema.getId(entity) == 0) {
      throw ArgumentError('data_x: putIfAbsent needs an id, and 0 asks for a new one; use put()');
    }
  }

  bool _putIfAbsent(T entity) {
    final key = schema.idKind.encode(schema.getId(entity));
    if (_db._readTxn((t) => t.getWith(name, key, (_) => true)) ?? false) return false;
    putSync(entity);
    return true;
  }

  T? _update(Object id, T Function(T current) change) {
    final current = _getSync(id);
    if (current == null) return null;
    final next = change(current);
    if (schema.getId(next) != id) {
      throw ArgumentError('data_x: update($id) of $name returned an entity with the id ${schema.getId(next)}');
    }
    return putSync(next);
  }

  // ---- deletes (typed wrappers are generated per entity) ----------------------------

  OpBatch _deletes(List<Object> ids) {
    final b = OpBatch();
    for (final id in ids) {
      b.delete(name, schema.idKind.encode(id));
    }
    return b;
  }

  int _deleteSync(Iterable<Object>? ids) {
    if (ids == null) {
      return opResult(_db._writeBatchSync(OpBatch()..clearCollection(name), _ChangeSet()..all(name)), 0);
    }
    final list = ids.toList(growable: false);
    if (list.isEmpty) return 0;
    return _sumResults(_db._writeBatchSync(_deletes(list), _ChangeSet()..addAll(name, list)), list.length);
  }

  Future<int> _delete(Iterable<Object>? ids) async {
    if (ids == null) {
      return opResult(await _db._writeBatch(OpBatch()..clearCollection(name), _ChangeSet()..all(name)), 0);
    }
    final list = ids.toList(growable: false);
    if (list.isEmpty) return 0;
    return _sumResults(await _db._writeBatch(_deletes(list), _ChangeSet()..addAll(name, list)), list.length);
  }

  // ---- reads ----------------------------------------------------------------------

  int _countSync() => _db._readTxn((t) => t.info(name))?.count ?? 0;

  /// Entities for [ids] (null where missing), in one native call.
  List<T?> _getManySync(List<Object> ids) {
    if (ids.isEmpty) return const [];
    final kind = schema.idKind;
    final cache = _cache();
    final out = List<T?>.filled(ids.length, null);
    final missing = <int>[]; // positions to read from the engine
    for (var i = 0; i < ids.length; i++) {
      final hit = cache?.lookup(ids[i]) ?? _miss;
      if (identical(hit, _miss)) {
        missing.add(i);
      } else {
        out[i] = hit as T;
      }
    }
    if (missing.isEmpty) return out;
    // Decoded straight from native memory: generated decoders copy what they keep.
    _db._readTxn(
      (t) => t.getManyWith(name, [for (final i in missing) kind.encode(ids[i])], (j, v) {
        final id = ids[missing[j]];
        final e = schema.decode(id, RecordReader.of(v));
        cache?.put(id, e);
        return out[missing[j]] = e;
      }),
    );
    return out;
  }

  /// The entity with [id], or null, in one native call (none when cached).
  T? _getSync(Object id) {
    final cache = _cache();
    if (cache != null) {
      final hit = cache.lookup(id);
      if (!identical(hit, _miss)) return hit as T;
    }
    final e = _db._readTxn(
      (t) => t.getWith(name, schema.idKind.encode(id), (v) => schema.decode(id, RecordReader.of(v))),
    );
    if (e != null) cache?.put(id, e);
    return e;
  }

  @override
  String toString() => 'EntityTable<$T>($name)';
}

/// Native key range: the primary key ([index] null) or a secondary index.
final class _Range(final String? index, final Bound lower, final Bound upper);

const _unbounded = 0xffffffff;

/// An immutable query; [S] is its stage (see [QStart]). Index conditions run in
/// the engine; `filter` and `sortBy` run in Dart on decoded entities.
final class Query<T, S>._(
  final EntityTable<T> _table, [
  final _Range? _range,
  final List<bool Function(T)> _filters = const [],
  final int Function(T, T)? _sort,
  final bool _reverse = false,
  final List<IncludeSpec<T>> _includes = const [],
]) {
  Query<T, S2> _to<S2>({
    _Range? range,
    List<bool Function(T)>? filters,
    int Function(T, T)? sort,
    bool? reverse,
    List<IncludeSpec<T>>? includes,
  }) => Query<T, S2>._(
    _table,
    range ?? _range,
    filters ?? _filters,
    sort ?? _sort,
    reverse ?? _reverse,
    includes ?? _includes,
  );

  bool get _pushDown {
    if (_filters.isNotEmpty || _sort != null) return false;
    final index = _range?.index;
    return index == null || !_table.schema.index(index).multiEntry;
  }

  static void _checkPage(int? limit, int skip) {
    if (limit != null && limit < 0) throw RangeError.value(limit, 'limit', 'must not be negative');
    if (skip < 0) throw RangeError.value(skip, 'skip', 'must not be negative');
  }

  static List<X> _page<X>(List<X> rows, int? limit, int skip) {
    if (skip == 0 && limit == null) return rows;
    final start = skip.clamp(0, rows.length);
    final end = limit == null ? rows.length : (start + limit).clamp(start, rows.length);
    return rows.sublist(start, end);
  }

  List<T> _run(int? limit, int skip) {
    _checkPage(limit, skip);
    if (limit == 0) return const [];
    final table = _table;
    final name = table.name;
    final push = _pushDown;
    final range = _range ?? _Range(null, Bound.unbounded, Bound.unbounded);
    final cache = table._cache();
    return table._db._readTxn((t) {
      final nativeOffset = push ? skip : 0;
      final nativeLimit = push ? (limit ?? _unbounded) : _unbounded;
      // Records are decoded straight from native memory (decoders copy what
      // they keep); only primary keys that outlive the scan are copied.
      var rows = <T>[];
      if (range.index == null) {
        t.scanWith(
          name,
          (k, v) => rows.add(table._decodeCached(cache, k, v)),
          lower: range.lower,
          upper: range.upper,
          reverse: _reverse,
          offset: nativeOffset,
          limit: nativeLimit,
        );
      } else {
        final pks = _primaryKeys(
          t,
          index: table._indexId(range.index!),
          range: range,
          offset: nativeOffset,
          limit: nativeLimit,
        );
        rows = _byPrimaryKeys(t, cache, pks);
      }
      if (_filters.isNotEmpty) {
        rows = [
          for (final r in rows)
            if (_filters.every((f) => f(r))) r,
        ];
      }
      if (_sort != null) rows.sort(_sort);
      return push ? rows : _page(rows, limit, skip);
    });
  }

  /// The entities stored under [pks] (in order, missing ones skipped): cached
  /// instances where possible, the rest read in one native call.
  List<T> _byPrimaryKeys(NativeTxn t, _Entries? cache, List<Uint8List> pks) {
    final table = _table;
    if (cache == null) {
      return [for (final r in t.getManyWith(table.name, pks, (i, v) => table._decode(pks[i], v))) ?r];
    }
    final kind = table.schema.idKind;
    final found = List<T?>.filled(pks.length, null);
    final missing = <int>[];
    for (var i = 0; i < pks.length; i++) {
      final hit = cache.lookup(kind.decode(pks[i]));
      if (identical(hit, _miss)) {
        missing.add(i);
      } else {
        found[i] = hit as T;
      }
    }
    if (missing.isNotEmpty) {
      t.getManyWith(table.name, [for (final i in missing) pks[i]], (j, v) {
        final pk = pks[missing[j]];
        return found[missing[j]] = table._decodeCached(cache, pk, v);
      });
    }
    return [for (final r in found) ?r];
  }

  /// Primary keys (copies) of the index entries in [range], first occurrence
  /// only (a multi-entry index can list one entity under several keys).
  List<Uint8List> _primaryKeys(
    NativeTxn t, {
    required int index,
    required _Range range,
    int offset = 0,
    int limit = _unbounded,
  }) {
    final seen = <String>{};
    final pks = <Uint8List>[];
    t.scanWith(
      _table.name,
      (_, pk) {
        if (seen.add(String.fromCharCodes(pk))) pks.add(Uint8List.fromList(pk));
      },
      index: index,
      lower: range.lower,
      upper: range.upper,
      reverse: _reverse,
      offset: offset,
      limit: limit,
    );
    return pks;
  }

  List<T> _withIncludes(List<T> rows) {
    if (_includes.isEmpty || rows.isEmpty) return rows;
    final graph = _Graph();
    final out = graph.attach(_table, rows, _includes);
    graph.fixUp();
    return out;
  }

  /// Ids of the matches. Without Dart-side filters or sorting only keys are read.
  List<Object> _ids() {
    if (_filters.isNotEmpty || _sort != null) return [for (final e in _run(null, 0)) _table.schema.getId(e)];
    final range = _range ?? _Range(null, Bound.unbounded, Bound.unbounded);
    final kind = _table.schema.idKind;
    return _table._db._readTxn((t) {
      if (range.index != null) {
        return [for (final pk in _primaryKeys(t, index: _table._indexId(range.index!), range: range)) kind.decode(pk)];
      }
      final ids = <Object>[];
      t.scanWith(
        _table.name,
        (k, _) => ids.add(kind.decode(k)),
        lower: range.lower,
        upper: range.upper,
        reverse: _reverse,
      );
      return ids;
    });
  }

  // ---- terminal methods -------------------------------------------------------------

  /// The matches: all of them, or at most [limit] after skipping [skip]
  /// (`get()`, `get(limit: 10)`, `get(limit: 10, skip: 20)`).
  /// Without Dart-side filters or sorting the page is cut in the engine.
  List<T> getSync({int? limit, int skip = 0}) => _withIncludes(_run(limit, skip));

  Future<List<T>> get({int? limit, int skip = 0}) async => getSync(limit: limit, skip: skip);

  /// The first match, or null.
  T? getFirstSync() {
    final rows = getSync(limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<T?> getFirst() async => getFirstSync();

  /// Number of matches. Without conditions this reads one counter; with an
  /// index condition only index entries are read.
  int countSync() {
    final range = _range;
    if (range == null && _filters.isEmpty) return _table._countSync();
    if (range == null || _filters.isNotEmpty) return _ids().length;
    // Index condition only: the engine counts, nothing crosses the boundary.
    final index = range.index;
    return _table._db._readTxn(
      (t) => t.count(
        _table.name,
        index: index == null ? null : _table._indexId(index),
        lower: range.lower,
        upper: range.upper,
        distinct: index != null && _table.schema.index(index).multiEntry,
      ),
    );
  }

  Future<int> count() async => countSync();

  /// Deletes every match; returns how many were deleted.
  int deleteAllSync() => _range == null && _filters.isEmpty ? _table._deleteSync(null) : _table._deleteSync(_ids());

  Future<int> deleteAll() => _range == null && _filters.isEmpty ? _table._delete(null) : _table._delete(_ids());

  /// Emits the matches (all, or a page like [getSync]) now when
  /// [fireImmediately], and again after every commit that changed the table.
  Stream<List<T>> watch({int? limit, int skip = 0, bool fireImmediately = true}) => _table._db._watch(
    (c) => c.collection == _table.name,
    () => getSync(limit: limit, skip: skip),
    fireImmediately: fireImmediately,
  );

  @override
  String toString() => 'Query<$T, $S>(${_table.name})';
}

/// Methods available until the first `filter`.
extension QueryWhereStage<T> on Query<T, QAfterWhere> {
  /// Reverses key / index order.
  Query<T, QAfterWhere> reversed() => _to(reverse: !_reverse);
}

/// Dart-side filtering and sorting.
extension QueryFilterStage<T> on Query<T, QAfterFilter> {
  /// Keeps entities for which [test] is true (runs in Dart on every candidate).
  Query<T, QAfterFilter> filter(bool Function(T entity) test) => _to(filters: [..._filters, test]);

  /// Sorts by [key] in Dart (index order otherwise). Nulls sort first.
  Query<T, QAfterSort> sortBy<C extends Comparable<Object?>>(C? Function(T entity) key, {bool descending = false}) =>
      _to(
        sort: (a, b) {
          final ka = key(a), kb = key(b);
          final c = ka == null ? (kb == null ? 0 : -1) : (kb == null ? 1 : ka.compareTo(kb));
          return descending ? -c : c;
        },
      );
}

// ---- support for generated code (data_x_generator); not public API -------------------

/// Restricts a query to keys of index [index] between [lower] and [upper].
Query<T, QAfterWhere> $dxWhereIndex<T>(Query<T, QStart> q, String index, Bound lower, Bound upper) {
  q._table._indexId(index);
  if (q._range != null) throw StateError('data_x: a query can use one index condition');
  return q._to(range: _Range(index, lower, upper));
}

/// Restricts a query to ids between [lower] and [upper] (null = unbounded).
Query<T, QAfterWhere> $dxWhereId<T>(
  Query<T, QStart> q,
  Object? lower,
  Object? upper, {
  bool includeLower = true,
  bool includeUpper = true,
}) {
  final kind = q._table.schema.idKind;
  return q._to(
    range: _Range(
      null,
      lower == null ? Bound.unbounded : Bound(kind.encode(lower), inclusive: includeLower),
      upper == null ? Bound.unbounded : Bound(kind.encode(upper), inclusive: includeUpper),
    ),
  );
}

/// Restricts a query to `String` ids starting with [prefix].
Query<T, QAfterWhere> $dxWhereIdPrefix<T>(Query<T, QStart> q, String prefix) {
  final lower = const Utf8Encoder().convert(prefix);
  final upper = prefixSuccessor(lower);
  return q._to(range: _Range(null, Bound(lower), upper == null ? Bound.unbounded : Bound(upper, inclusive: false)));
}

/// Loads [spec] (a relation and the ones below it) for every result of [q].
Query<T, S> $dxInclude<T, S extends QAfterSort>(Query<T, S> q, IncludeSpec<T> spec) =>
    q._to<S>(includes: [...q._includes, spec]);

T? $dxGetByIdSync<T>(Query<T, QStart> q, Object id) {
  final found = q._table._getSync(id);
  if (found == null || q._includes.isEmpty) return found;
  return q._withIncludes([found]).first;
}

List<T?> $dxGetByIdsSync<T>(Query<T, QStart> q, Iterable<Object> ids) {
  final found = q._table._getManySync(ids.toList(growable: false));
  if (q._includes.isEmpty) return found;
  final present = q._withIncludes([for (final e in found) ?e]);
  var i = 0;
  return [for (final e in found) e == null ? null : present[i++]];
}

Stream<T?> $dxWatchById<T>(Query<T, QStart> q, Object id, {required bool fireImmediately}) => q._table._db._watch(
  (c) => c.collection == q._table.name && (c.keys == null || c.keys!.contains(id)),
  () => $dxGetByIdSync(q, id),
  fireImmediately: fireImmediately,
);

T? $dxUpdateSync<T>(EntityTable<T> t, Object id, T Function(T current) change) =>
    t._db.writeSync(() => t._update(id, change));

Future<T?> $dxUpdate<T>(EntityTable<T> t, Object id, T Function(T current) change) =>
    t._db.write(() => t._update(id, change));

bool $dxDeleteSync<T>(EntityTable<T> t, Object id) => t._deleteSync([id]) == 1;

Future<bool> $dxDelete<T>(EntityTable<T> t, Object id) async => await t._delete([id]) == 1;

int $dxDeleteAllSync<T>(EntityTable<T> t, Iterable<Object>? ids) => t._deleteSync(ids);

Future<int> $dxDeleteAll<T>(EntityTable<T> t, Iterable<Object>? ids) => t._delete(ids);

/// The included relations of one query result. Every entity appears once per
/// (table, id) as its linked instance; relations are filled in after all
/// instances exist, so links pointing back reach the same instances:
/// - a loaded backlink (`car.passengers`) sets each child's inverse forward
///   link (`passenger.car`) to the parent;
/// - a loaded forward link (`passenger.car`) whose target has an inverse
///   backlink not loaded itself fills it with the children of this result that
///   point to that target (like Entity Framework: possibly not every child).
final class _Graph {
  final Map<String, Map<Object, Object?>> _seen = {};

  /// Backlinks loaded from the store (complete lists), per instance.
  final Map<Object, Set<int>> _complete = Map.identity();

  /// Inverse backlinks to fill from this result: target → slot → children.
  final Map<Object, Map<int, List<Object?>>> _back = Map.identity();

  E _wrap<E>(EntitySchema<E> schema, E entity) {
    final byId = _seen.putIfAbsent(schema.name, () => {});
    final id = schema.getId(entity);
    final known = byId[id];
    if (known != null) return known as E;
    final linked = schema.linked?.call(entity) ?? entity;
    byId[id] = linked;
    return linked;
  }

  /// Linked instances of [rows] with [specs] loaded below them.
  List<E> attach<E>(EntityTable<E> table, List<E> rows, List<IncludeSpec<E>> specs) {
    final linked = [for (final e in rows) _wrap(table.schema, e)];
    if (linked.isEmpty) return linked;
    for (final spec in specs) {
      spec.link.accept(_Loader<E>(this, table, linked, spec));
    }
    return linked;
  }

  void _markComplete(Object parent, int slot) => _complete.putIfAbsent(parent, Set.new).add(slot);

  /// Records [child] for the inverse backlink [slot] of [target]; the list has
  /// the element type the relation field expects.
  void _backRef<C>(Object target, int slot, C child) =>
      (_back.putIfAbsent(target, () => {}).putIfAbsent(slot, () => <C>[]) as List<C>).add(child);

  /// Fills inverse backlinks that were not loaded from the store.
  void fixUp() {
    for (final MapEntry(key: target, value: slots) in _back.entries) {
      for (final MapEntry(key: slot, value: children) in slots.entries) {
        if (_complete[target]?.contains(slot) ?? false) continue;
        (target as DxLinked).$dxSetLink(slot, children);
      }
    }
  }
}

final class _Loader<T>(final _Graph graph, final EntityTable<T> table, final List<T> rows, final IncludeSpec<T> spec)
    implements LinkVisitor<T, void> {
  int get _slot => table.schema.links.indexOf(spec.link);

  @override
  void forward<E>(ForwardLinkDef<T, E> link) {
    final target = table._db.table(link.target());
    final ids = <Object>{for (final e in rows) ?link.foreignKey(e)}.toList();
    final found = target._getManySync(ids);
    final byId = <Object, E>{};
    for (var i = 0; i < ids.length; i++) {
      final f = found[i];
      if (f != null) byId[ids[i]] = graph._wrap(target.schema, f);
    }
    graph.attach(target, byId.values.toList(), spec.nested.cast<IncludeSpec<E>>());
    final slot = _slot;
    final inverse = link.inverse;
    for (final e in rows) {
      final value = switch (link.foreignKey(e)) {
        null => null,
        final fk => byId[fk],
      };
      (e as DxLinked).$dxSetLink(slot, value);
      if (value != null && inverse != null) graph._backRef<T>(value as Object, inverse, e);
    }
  }

  @override
  void backward<E>(BacklinkDef<T, E> link) {
    final target = table._db.table(link.target());
    final kind = table.schema.idKind;
    final targetQuery = target.query();
    final index = target._indexId(link.index);
    final cache = target._cache();
    // One snapshot: the children's primary keys per parent, then all children in one read.
    final (perRow, children) = table._db._readTxn((t) {
      final perRow = [
        for (final e in rows)
          () {
            final key = kind.foreignKey(table.schema.getId(e));
            return targetQuery._primaryKeys(t, index: index, range: _Range(link.index, Bound(key), Bound(key)));
          }(),
      ];
      final seen = <String>{};
      final all = [
        for (final pks in perRow)
          for (final pk in pks)
            if (seen.add(String.fromCharCodes(pk))) pk,
      ];
      return (perRow, targetQuery._byPrimaryKeys(t, cache, all));
    });
    final targetKind = target.schema.idKind;
    final byId = <Object, E>{for (final c in children) target.schema.getId(c): graph._wrap(target.schema, c)};
    graph.attach(target, byId.values.toList(), spec.nested.cast<IncludeSpec<E>>());
    final slot = _slot;
    final inverse = link.inverse;
    for (var i = 0; i < rows.length; i++) {
      final parent = rows[i];
      final list = <E>[for (final pk in perRow[i]) ?byId[targetKind.decode(pk)]];
      (parent as DxLinked).$dxSetLink(slot, list);
      graph._markComplete(parent as Object, slot);
      if (inverse != null) {
        for (final child in list) {
          (child as DxLinked).$dxSetLink(inverse, parent);
        }
      }
    }
  }
}
