import 'package:flutter/services.dart';

const _channel = MethodChannel('devicemesh/app');

/// Sends the app to the background without finishing the activity, so a
/// running mesh (coordinator or worker) keeps going after a Back press.
Future<void> moveAppToBackground() async {
  try {
    await _channel.invokeMethod<void>('moveToBackground');
  } on PlatformException {
    // Not on Android / channel missing: nothing to do.
  } on MissingPluginException {
    // Tests or non-Android hosts.
  }
}
