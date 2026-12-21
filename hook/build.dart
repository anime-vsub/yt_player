import 'package:code_assets/code_assets.dart';
import 'package:flutter_rust_bridge_hooks/flutter_rust_bridge_hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    // `buildCodeAssets` is false on platforms that have no native code at all
    // (web). Ask only then for a Cargo triple, which `native_toolchain_rust`
    // cannot produce for the web.
    if (!input.config.buildCodeAssets) return;
    if (!OS.values.contains(input.config.code.targetOS)) return;

    await const FlutterRustBridgeNativeAssetsBuilder(
      cratePath: 'core/yt_player_core',
    ).run(input: input, output: output);
  });
}
