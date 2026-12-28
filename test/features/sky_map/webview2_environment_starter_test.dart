import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mlastro_skymap/features/sky_map/data/webview2_environment_starter.dart';

final _failed = PlatformException(code: 'environment_creation_failed');

/// Fails the first [failures] calls, then succeeds. Records every call.
class _FakeInit {
  _FakeInit(this.failures, {this.failFallback = false});
  int failures;
  final bool failFallback;
  final calls = <String?>[];

  Future<void> call({String? userDataPath}) async {
    calls.add(userDataPath);
    if (userDataPath != null) {
      if (failFallback) throw _failed;
      return;
    }
    if (failures > 0) {
      failures--;
      throw _failed;
    }
  }
}

void main() {
  late List<Duration> waits;

  WebView2EnvironmentStarter starter(
    _FakeInit init, {
    String? fallback = r'C:\fb',
  }) => WebView2EnvironmentStarter(
    initialize: init.call,
    fallbackUserDataPath: fallback,
    wait: (d) async => waits.add(d),
  );

  setUp(() => waits = []);

  test('succeeds first time without waiting', () async {
    final init = _FakeInit(0);
    await starter(init).start();
    expect(init.calls, [null]);
    expect(waits, isEmpty);
  });

  test('retries the default folder with growing delays', () async {
    final init = _FakeInit(2);
    await starter(init).start();
    expect(init.calls, [null, null, null]);
    expect(waits, const [Duration(milliseconds: 500), Duration(seconds: 1)]);
  });

  test('uses the fallback folder after all default attempts fail', () async {
    final init = _FakeInit(99);
    await starter(init).start();
    expect(init.calls, [null, null, null, null, null, r'C:\fb']);
    expect(waits, WebView2EnvironmentStarter.defaultRetryDelays);
  });

  test('already initialized counts as success', () async {
    var calls = 0;
    await WebView2EnvironmentStarter(
      initialize: ({String? userDataPath}) async {
        calls++;
        throw PlatformException(code: 'environment_already_initialized');
      },
      fallbackUserDataPath: null,
      wait: (d) async => waits.add(d),
    ).start();
    expect(calls, 1);
    expect(waits, isEmpty);
  });

  test('throws a user-facing error when everything fails', () async {
    final init = _FakeInit(99, failFallback: true);
    await expectLater(
      starter(init).start(),
      throwsA(
        isA<WebView2StartException>().having((e) => e.cause, 'cause', _failed),
      ),
    );
    expect(init.calls.last, r'C:\fb');
  });

  test(
    'without a fallback folder it stops after the default attempts',
    () async {
      final init = _FakeInit(99);
      await expectLater(
        starter(init, fallback: null).start(),
        throwsA(isA<WebView2StartException>()),
      );
      expect(init.calls, [null, null, null, null, null]);
    },
  );
}
