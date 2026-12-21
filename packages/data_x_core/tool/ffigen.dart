// Regenerates lib/src/ffi/bindings.g.dart from native/include/data_x.h:
//   dart run tool/ffigen.dart
import 'dart:io';

import 'package:ffigen/ffigen.dart';

/// Short, non-blocking calls: marked leaf (no safepoint transition).
const _leaf = {
  'dx_get',
  'dx_get_many',
  'dx_scan',
  'dx_index_scan',
  'dx_count',
  'dx_txn_id',
  'dx_collection_info',
  'dx_collections',
  'dx_last_error',
  'dx_version',
  'dx_free',
};

Future<void> main() async {
  final packageRoot = Platform.script.resolve('../');
  final header = packageRoot.resolve('../../native/include/data_x.h');
  await FfiGenerator(
    input: Input(entryPoints: [header], include: (uri) => uri == header),
    output: Output(
      dart: DartOutput(path: packageRoot.resolve('lib/src/ffi/bindings.g.dart')),
      style: const NativeExternalBindings(assetId: 'package:data_x_core/data_x'),
      preamble:
          '// Native bindings to the data_x engine. Generated; do not edit.\n'
          '// ignore_for_file: type=lint, unused_field\n',
      commentType: const CommentType(CommentStyle.any, CommentLength.full),
    ),
    visitors: [
      Visitor(
        func: (node) {
          if (node.originalName.startsWith('dx_')) node.isIncluded = true;
          if (_leaf.contains(node.originalName)) node.isLeaf = true;
        },
        struct: (node) {
          if (node.originalName.startsWith('Dx')) node.isIncluded = true;
        },
        macroConstant: (node) {
          if (node.originalName.startsWith('DX_')) node.isIncluded = true;
        },
      ),
    ],
  ).generate();
}
