/// data_x for Flutter: the data_x_core API with a `DataXContext` that opens in
/// the app's private storage (keys in secure storage), plus lifecycle glue.
library;

export 'package:data_x_core/data_x_core.dart' hide $DataX, $DxUpgrade, $dxCloseThen, $dxOf, DataXContext;

export 'src/context.dart';
export 'src/messages.g.dart' show FileProtection;
export 'src/test_storage.dart' show DataXFlutter, TestStorage;
