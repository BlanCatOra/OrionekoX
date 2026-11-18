import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/container/ox_platform_container_channel.dart';

void main() {
  testWidgets('container command accepts the structured native response', (
    tester,
  ) async {
    const channel = MethodChannel('orionekox/container-contract-check');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'runCommand');
      return {'ok': true, 'exit': 0, 'output': 'container output', 'error': ''};
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final bridge = OxPlatformContainerChannel(channel: channel);
    expect(await bridge.runCommand('printf output'), 'container output');
  });
}
