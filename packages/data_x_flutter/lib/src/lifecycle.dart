import 'dart:io';

import 'package:data_x_core/data_x_core.dart';
import 'package:flutter/widgets.dart';

/// Ties [DataX] databases to the app lifecycle.
///
/// When the app goes to the background the WAL is checkpointed (so a killed app
/// reopens fast), and on memory pressure the page caches are trimmed. Committed
/// data is durable without this; it only keeps files small and memory low.
final class DataXLifecycle with WidgetsBindingObserver {
  DataXLifecycle._();

  static final DataXLifecycle _instance = DataXLifecycle._();
  final Set<DataX> _databases = {};

  /// Starts managing [db] until [detach] or the database is closed.
  static void attach(DataX db) {
    final self = _instance;
    if (self._databases.isEmpty) {
      if (_inPlainTest) return;
      WidgetsBinding.instance.addObserver(self);
    }
    self._databases.add(db);
  }

  /// Whether this is a unit test without widgets: there is no lifecycle to follow.
  static bool get _inPlainTest {
    if (!Platform.environment.containsKey('FLUTTER_TEST')) return false;
    try {
      WidgetsBinding.instance;
      return false;
    } on Object {
      return true;
    }
  }

  /// Stops managing [db].
  static void detach(DataX db) {
    final self = _instance;
    if (self._databases.remove(db) && self._databases.isEmpty) {
      WidgetsBinding.instance.removeObserver(self);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state case .paused || .detached) {
      for (final db in [..._databases]) {
        if (db.isClosed) {
          detach(db);
          continue;
        }
        try {
          // Never waits: while a write or a reader of another isolate is active,
          // the engine does it as soon as that is done.
          db.checkpoint(wait: false);
        } on Object catch (_) {
          // Best effort; the automatic checkpoint catches up later.
        }
      }
    }
  }

  @override
  void didHaveMemoryPressure() {
    for (final db in [..._databases]) {
      if (!db.isClosed) db.releaseMemory();
    }
  }
}

/// Lifecycle helpers on [DataX].
extension DataXLifecycleExtension on DataX {
  /// Checkpoints when the app is backgrounded and trims caches on memory pressure.
  DataX manageLifecycle() {
    DataXLifecycle.attach(this);
    return this;
  }
}
