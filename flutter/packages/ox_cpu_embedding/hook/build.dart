import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final os = input.config.code.targetOS;
    if (os != OS.linux && os != OS.android) return;
    await CBuilder.library(
      name: 'ox_cpu_embedding',
      assetName: 'ox_cpu_embedding.dart',
      sources: ['native/embedding.c'],
      includes: ['native/third_party'],
      libraries: ['dl', 'm'],
    ).run(input: input, output: output);
    output.dependencies.add(
      input.packageRoot.resolve('native/third_party/onnxruntime_c_api.h'),
    );
  });
}
