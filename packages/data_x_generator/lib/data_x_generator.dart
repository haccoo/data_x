import 'package:build/build.dart';
import 'package:source_gen/source_gen.dart';

import 'src/generator.dart';

/// Builder factory referenced by build.yaml: writes `<file>.x.dart` parts for
/// libraries that declare a `DataXContext`.
Builder dataXBuilder(BuilderOptions options) => PartBuilder(
  [DataXGenerator()],
  '.x.dart',
  header:
      '// GENERATED CODE - DO NOT MODIFY BY HAND\n'
      '// ignore_for_file: type=lint, unused_element, unnecessary_null_comparison, unnecessary_cast',
  options: options,
);
