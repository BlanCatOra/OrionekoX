import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_sessions.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

import 'harness_review_regression_test.dart' as fixture;

void main() {
  test(
    'cancel wakes an idle turn response after the first client delta',
    () async {
      final bridge = fixture.BridgeFixture(
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      )..holdStream = true;
      addTearDown(bridge.close);
      final received = Completer<void>();
      final terminals = <String>[];
      final handle = OxHarnessTransport().turn(
        config: bridge.config,
        sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
        owner: 'owner',
        userId: 'u',
        rows: fixture.rows('u'),
        callbacks: OxHarnessTurnCallbacks(
          onText: (_) {
            if (!received.isCompleted) received.complete();
          },
          onDone: (_, _) => terminals.add('done'),
          onError: (_) => terminals.add('error'),
        ),
      );
      await received.future;
      await Future<void>.delayed(Duration.zero);
      handle.cancel();
      var settled = false;
      await handle.done
          .then<void>((_) {
            settled = true;
          })
          .timeout(const Duration(milliseconds: 250), onTimeout: () {});
      final completedBeforeServerRelease = settled;
      bridge.release.complete();
      await handle.done;
      expect(completedBeforeServerRelease, isTrue);
      expect(terminals, isEmpty);
    },
  );
}
