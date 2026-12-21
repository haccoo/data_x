# data_x example

A scenario app for [data_x_flutter](https://pub.dev/packages/data_x_flutter). Each screen shows the code it runs:

| Scenario | What it shows |
|---|---|
| Relations & includes | nested includes, back-references, Entity Framework style fix-up |
| Queries | index conditions, filters, sorting, paging, `count()`, with timings |
| Key-value box | dynamic settings that drive the app's theme live, typed notes |
| Transactions & watch | transfers that commit all or nothing, 50 concurrent transfers |
| Maintenance | size on disk, stats, checkpoint, integrity check, compaction |
| Benchmark | data_x against Hive CE and ObjectBox, on your device |

```bash
flutter run
```

The database is defined in [`lib/database/database.dart`](lib/database/database.dart). Its generated part comes from `dart run build_runner build`.
