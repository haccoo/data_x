/// Errors raised by data_x. [code] is the engine status code (negative); errors
/// found by the Dart side alone use codes from -200 down.
sealed class DataXException(final int code, final String message) implements Exception {
  static DataXException fromCode(int code, String message) => switch (code) {
    -6 => WrongKeyException(code, message),
    -7 => KeyRequiredException(code, message),
    -2 || -3 => CorruptionException(code, message),
    -4 => UnsupportedVersionException(code, message),
    -5 => DatabaseLockedException(code, message),
    -16 => UniqueViolationException(code, message),
    -12 || -13 || -14 || -15 => CollectionException(code, message),
    -19 => DatabaseClosedException(code, message),
    _ => DataXError(code, message),
  };

  @override
  String toString() => '$runtimeType($code): $message';
}

/// The key does not match the database.
final class WrongKeyException(super.code, super.message) extends DataXException;

/// The database exists and is encrypted, but its managed key is gone from the
/// platform's secure storage, so its data cannot be read. Nothing was changed.
/// To start over, delete the database (`deleteDatabase()`) and open it again.
final class KeyLostException(super.code, super.message) extends DataXException;

/// The platform's secure storage could not hand over (or store) the managed key
/// right now, for example before the device is unlocked for the first time after a
/// restart. Nothing was changed and the key is not lost: try again later.
final class KeyUnavailableException(super.code, super.message) extends DataXException;

/// The database was written by a newer version of the app (its schema version)
/// or of data_x (its file format). Nothing was changed.
final class UnsupportedVersionException(super.code, super.message) extends DataXException;

/// The database is encrypted and no key was given.
final class KeyRequiredException(super.code, super.message) extends DataXException;

/// The file is not a data_x database, or a page failed its checksum/authentication.
final class CorruptionException(super.code, super.message) extends DataXException;

/// Another process holds the database open.
final class DatabaseLockedException(super.code, super.message) extends DataXException;

/// A put would create a second entry with the same unique index key. Nothing was written.
final class UniqueViolationException(super.code, super.message) extends DataXException;

/// A collection or index is missing, already exists, or has another kind.
final class CollectionException(super.code, super.message) extends DataXException;

/// The database was closed.
final class DatabaseClosedException(super.code, super.message) extends DataXException;

/// Any other engine error (I/O, invalid argument, internal error, ...).
final class DataXError(super.code, super.message) extends DataXException;
