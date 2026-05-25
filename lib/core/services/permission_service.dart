import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionService {
  /// Request access to Photos/Gallery
  Future<bool> requestPhotoLibraryPermission() async {
    if (Platform.isAndroid) {
      // Android 13+: image_picker uses the system Photo Picker which handles
      // its own access — no READ_MEDIA_IMAGES permission needed or declared.
      // For Android 12 and below use generic storage permission.
      try {
        final sdkInt = await _getAndroidSdkInt();
        if (sdkInt >= 33) {
          return true;
        }
        return _requestPermission(
            Permission.storage, "We need access to your gallery to upload images.");
      } catch (_) {
        return _requestPermission(
            Permission.storage, "We need access to your gallery to upload images.");
      }
    }
    // iOS
    return _requestPermission(
        Permission.photos, "We need access to your gallery to upload images.");
  }

  /// Request access to Camera
  Future<bool> requestCameraPermission() async {
    return _requestPermission(
        Permission.camera, "We need access to your camera to take photos.");
  }

  /// Request access to Microphone
  Future<bool> requestMicrophonePermission() async {
    return _requestPermission(Permission.microphone,
        "We need access to your microphone for voice commands.");
  }

  /// Request access to Notifications (Android 13+)
  Future<bool> requestNotificationPermission({bool showDialog = true}) async {
    if (Platform.isAndroid) {
      try {
        final sdkInt = await _getAndroidSdkInt();
        if (sdkInt < 33) return true;
      } catch (_) {
        return true;
      }
    }

    return _requestPermission(Permission.notification,
        "Enable notifications to receive your scheduled reminders.", showDialog: showDialog);
  }

  /// Whether runtime notification permission exists on this OS (iOS; Android 13+).
  Future<bool> needsNotificationRuntimePermission() async {
    if (Platform.isIOS) return true;
    if (Platform.isAndroid) {
      try {
        final sdkInt = await _getAndroidSdkInt();
        return sdkInt >= 33;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  /// Current notification authorization (granted if OS has no runtime prompt).
  Future<PermissionStatus> getNotificationPermissionStatus() async {
    if (!await needsNotificationRuntimePermission()) {
      return PermissionStatus.granted;
    }
    return Permission.notification.status;
  }

  /// Prompts for notification permission; returns the new status (for in-app banners).
  Future<PermissionStatus> requestNotificationPermissionFromBanner() async {
    if (!await needsNotificationRuntimePermission()) {
      return PermissionStatus.granted;
    }
    return Permission.notification.request();
  }

  /// Opens the system Settings page for this app.
  Future<void> openSystemSettings() async {
    await openAppSettings();
  }

  /// Request Storage Permission (For Files/Downloads)
  Future<bool> requestStoragePermission() async {
    if (Platform.isIOS)
      return true; // iOS doesn't need explicit storage for app documents

    if (Platform.isAndroid) {
      try {
        final sdkInt = await _getAndroidSdkInt();
        if (sdkInt >= 33) {
          return true; // Usually handled by scoped storage
        } else {
          return _requestPermission(
              Permission.storage, "Storage access is needed to save files.");
        }
      } catch (_) {
        return _requestPermission(
            Permission.storage, "Storage access is needed to save files.");
      }
    }
    return true;
  }

  /// Returns the Android SDK int without depending on device_info_plus.
  Future<int> _getAndroidSdkInt() async {
    // Use Platform.version which contains the Dart VM version, not Android SDK.
    // For Android SDK version we use a simple try/catch approach.
    // This is a fallback — callers should handle exceptions.
    if (!Platform.isAndroid) return 0;
    // Without device_info_plus, default to assuming modern Android (API 33+)
    // so we avoid requesting unnecessary permissions.
    // Override this if you add device_info_plus back to pubspec.yaml.
    debugPrint('PermissionService: device_info_plus not available, assuming SDK 33+');
    return 33;
  }

  /// Generic helper to request and handle permanent denial
  Future<bool> _requestPermission(
      Permission permission, String rationale, {bool showDialog = true}) async {
    final status = await permission.request();

    if (status.isGranted || status.isLimited) {
      return true;
    }

    if (status.isPermanentlyDenied && showDialog) {
      // No DialogService available — open settings directly
      await openAppSettings();
      return false;
    }

    return false;
  }
}
