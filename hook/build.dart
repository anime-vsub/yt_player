import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    // Web builds have no native code assets. Flutter still runs build hooks for
    // data assets there, so return without asking Cargo for a web target triple
    // (which native_toolchain_rust does not support).
    final codeConfig = input.config.json['code_assets'];
    final targetOs = codeConfig is Map ? codeConfig['target_os'] : null;
    if (targetOs == null || targetOs == 'web') return;

    await const FlutterRustBridgeNativeAssetsBuilder(
      cratePath: 'core/yt_player_core',
    ).run(input: input, output: output);
  });
}
