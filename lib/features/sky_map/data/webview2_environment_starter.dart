import 'dart:async';

import 'package:flutter/services.dart';

/// Creates the process-wide WebView2 environment, retrying when Windows
/// refuses it for a moment.
///
/// `environment_creation_failed` is usually transient: WebView2 browser
/// processes from a previous MLAstro Hub run can hold the user data folder for
/// a few seconds after the app closes (quick reopen, End task, installer
/// relaunch, runtime self-update). So the default folder is retried with
/// growing delays, then a separate fallback folder is tried once. The plugin
/// keeps no state after a failed attempt, so retrying in-process is safe.
class WebView2EnvironmentStarter {
  WebView2EnvironmentStarter({
    required this.initialize,
    required this.fallbackUserDataPath,
    this.retryDelays = defaultRetryDelays,
    Future<void> Function(Duration)? wait,
    void Function(String message)? log,
  }) : _wait = wait ?? Future<void>.delayed,
       _log = log ?? ((_) {});

  /// Waits between attempts on the default folder: about 7.5 s in total.
  static const defaultRetryDelays = [
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
  ];

  /// Calls `WebviewController.initializeEnvironment`; `null` means the
  /// plugin's default user data folder.
  final Future<void> Function({String? userDataPath}) initialize;

  /// Separate user data folder used when the default one keeps failing.
  /// `null` skips the fallback.
  final String? fallbackUserDataPath;

  final List<Duration> retryDelays;
  final Future<void> Function(Duration) _wait;
  final void Function(String message) _log;

  /// Completes when the environment exists. Throws [WebView2StartException]
  /// when every attempt failed.
  Future<void> start() async {
    Object? lastError;
    final attempts = retryDelays.length + 1;
    for (var i = 0; i < attempts; i++) {
      if (i > 0) {
        final delay = retryDelays[i - 1];
        _log(
          'WebView2 environment retry ${i + 1}/$attempts in ${delay.inMilliseconds} ms',
        );
        await _wait(delay);
      }
      final error = await _tryInitialize(null);
      if (error == null) {
        if (i > 0) _log('WebView2 environment created on attempt ${i + 1}');
        return;
      }
      lastError = error;
      _log('WebView2 environment attempt ${i + 1}/$attempts failed: $error');
    }

    final fallback = fallbackUserDataPath;
    if (fallback != null) {
      _log('WebView2 environment: trying fallback data folder $fallback');
      final error = await _tryInitialize(fallback);
      if (error == null) {
        _log('WebView2 environment created with fallback data folder');
        return;
      }
      lastError = error;
      _log('WebView2 environment fallback failed: $error');
    }

    throw WebView2StartException(lastError);
  }

  /// Returns `null` on success (or when the environment already exists),
  /// otherwise the error.
  Future<Object?> _tryInitialize(String? userDataPath) async {
    try {
      await initialize(userDataPath: userDataPath);
      return null;
    } on PlatformException catch (e) {
      if (e.code == 'environment_already_initialized') return null;
      return e;
    } catch (e) {
      return e;
    }
  }
}

/// WebView2 could not be started after all retries.
class WebView2StartException implements Exception {
  const WebView2StartException(this.cause);

  /// Last error from the plugin, for the log.
  final Object? cause;

  /// Shown on the Sky Map loading screen.
  static const userMessage =
      'Sky Map could not start because Microsoft Edge WebView2 did not respond.\n'
      'Please close MLAstro Hub completely and open it again. '
      'If this keeps happening, restart your PC.';

  @override
  String toString() => 'WebView2StartException: $cause';
}
