/// data_x: a NoSQL database for Dart and Flutter on a Rust storage engine.
///
/// ```dart
/// class const User({super.id = 0, required final String email, final int? age}) extends Entity<int>;
/// class const Settings({final bool darkMode = false, final String language = 'en'});
///
/// class AppDatabase() extends DataXContext {
///   this : super(name: 'app', version: 1);
///
///   EntityTable<User> get users => table<User>();
///   SingleBox<Settings> get settings => singleBox<Settings>('settings'); // one object
///   Box<String, dynamic> get cache => box<String, dynamic>('cache'); // values under keys
///
///   @override
///   void configure(Indexes ix) => ix.unique<User>((x) => x.email);
///
///   @override
///   DataXSchemas get schemas => _schemas; // from app_database.x.dart
/// }
///
/// final db = AppDatabase();
/// await db.open(directory: dir);
/// final ada = await db.users.put(const User(email: 'ada@example.com'));
/// final found = await db.users.query().emailEqualTo('ada@example.com').getFirst();
/// await db.settings.put(const Settings(darkMode: true));
/// await db.cache.put('users/1', {'name': 'Ada'});
/// ```
library;

export 'src/codec/bytes.dart' show BytesReader, BytesWriter;
export 'src/codec/codec.dart' show $DxCodec, DataXCodec, DynamicCodec, decodeWith, encodeWith;
export 'src/codec/keys.dart' show IndexKeyWriter, indexKey, maxIndexKeyLength, stringPrefixRange;
export 'src/codec/value.dart' show RecordReader, RecordWriter, Tag, ValueReader, ValueWriter;
export 'src/context.dart';
export 'src/data_x.dart'
    show
        $dxDelete,
        $dxDeleteAll,
        $dxDeleteAllSync,
        $dxDeleteSync,
        $dxGetByIdSync,
        $dxGetByIdsSync,
        $dxInclude,
        $dxUpdate,
        $dxUpdateSync,
        $dxWatchById,
        $dxWhereId,
        $dxWhereIdPrefix,
        $dxWhereIndex,
        Box,
        DataX,
        DataXChange,
        EntityTable,
        Migration,
        QAfterFilter,
        QAfterSort,
        QAfterWhere,
        QStart,
        Query,
        QueryFilterStage,
        QueryWhereStage,
        SingleBox;
export 'src/errors.dart';
export 'src/native/native.dart' show Bound, CompactionReport, DataXStats, Durability, EncryptionKey, IntegrityReport;
export 'src/repair.dart' show CorruptionAction, DamagedDatabase, RepairReport, WalRecoveryReport;
export 'src/schema.dart';
export 'src/version.dart';
