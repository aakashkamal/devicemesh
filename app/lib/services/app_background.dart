import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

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

/// Degrees the screen is turned from the device's natural orientation
/// (Android; 0 elsewhere or on failure). Needed to make camera frames
/// upright on devices whose natural orientation is landscape (tablets).
Future<int> displayRotationDegrees() async {
  try {
    return await _channel.invokeMethod<int>('displayRotation') ?? 0;
  } on PlatformException {
    return 0;
  } on MissingPluginException {
    return 0;
  }
}

bool _askedNotifications = false;

/// Starts the Android foreground service that keeps this phone reachable
/// while DeviceMesh is in the background (Battery Saver and OEM power
/// managers otherwise cut its network or freeze it within seconds, and the
/// other phones would think it died). Safe to call repeatedly; updates
/// the notification [text]. No-op elsewhere.
Future<void> startMeshService(String text) async {
  if (!_askedNotifications) {
    _askedNotifications = true;
    // Android 13+: without this the service still runs, only the
    // notification is hidden.
    try {
      await Permission.notification.request();
    } catch (_) {}
  }
  try {
    await _channel.invokeMethod<bool>('startMeshService', {'text': text});
  } on PlatformException {
    // ignore
  } on MissingPluginException {
    // iOS / tests
  }
}

/// Stops the service started by [startMeshService].
Future<void> stopMeshService() async {
  try {
    await _channel.invokeMethod<void>('stopMeshService');
  } on PlatformException {
    // ignore
  } on MissingPluginException {
    // iOS / tests
  }
}
