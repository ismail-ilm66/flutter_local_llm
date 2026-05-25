import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Writes timestamped log lines to `ApplicationDocumentsDirectory/llm_debug.log`.
///
/// Exists because Console.app / `log stream` / Xcode device console are all
/// unreliable against TestFlight builds on brand-new iOS versions. This logger
/// works regardless of whether Apple's logging infrastructure is cooperating —
/// you retrieve the log file either via in-app copy/share (see
/// `FileLogger.readAll`) or via Xcode → Devices and Simulators → Installed
/// Apps → gear icon → Download Container.
class FileLogger {
  static File? _file;
  static IOSink? _sink;
  static bool _initialized = false;

  static const int _maxSizeBytes = 5 * 1024 * 1024; // 5 MB cap

  /// Initialize the logger. Safe to call more than once.
  ///
  /// If this fails (e.g. path_provider not available), all subsequent `log`
  /// calls become no-ops but still pass through to stdout.
  static Future<void> init() async {
    if (_initialized) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/llm_debug.log');

      // Truncate if the file has grown beyond the cap. We keep only the most
      // recent session; cross-session history is rarely what you want when
      // debugging a TestFlight hang.
      if (await file.exists() && await file.length() > _maxSizeBytes) {
        await file.writeAsString('');
      }

      _file = file;
      _sink = file.openWrite(mode: FileMode.append);
      _initialized = true;

      log('===== session start: ${DateTime.now().toIso8601String()} '
          'pid=$pid platform=${Platform.operatingSystem} '
          '${Platform.operatingSystemVersion} =====');
      log('log file: ${file.path}');
    } catch (e, st) {
      // Last-ditch: still print so at least stdout shows the failure.
      // ignore: avoid_print
      print('[FileLogger] init failed: $e\n$st');
    }
  }

  /// Append a line to the log file. Also mirrors to stdout so `flutter run`
  /// / Xcode console still see it.
  ///
  /// Uses `Zone.root.print` on purpose: main.dart installs a zone that
  /// intercepts `print()` and forwards into this method, so calling
  /// ordinary `print` here would infinitely recurse.
  static void log(String line) {
    final stamp = DateTime.now().toIso8601String();
    final out = '[$stamp] $line';
    // Bypass any intercepting zone to avoid recursion with main.dart's
    // print-capturing ZoneSpecification.
    Zone.root.print(out);
    try {
      _sink?.writeln(out);
    } catch (_) {
      // Never let logging throw into callers.
    }
  }

  /// Force-flush the sink. Call before reading the file or on shutdown.
  static Future<void> flush() async {
    try {
      await _sink?.flush();
    } catch (_) {}
  }

  /// Read the whole log file as a single string, for in-app copy/share.
  /// Returns an empty string if the logger isn't initialized yet.
  static Future<String> readAll() async {
    await flush();
    final f = _file;
    if (f == null) return '';
    try {
      return await f.readAsString();
    } catch (e) {
      return '[FileLogger] failed to read log: $e';
    }
  }

  /// Absolute path on disk, for displaying in a debug dialog.
  static String? get filePath => _file?.path;

  /// Clear the log file. Useful before reproducing a bug so you only capture
  /// the relevant session.
  static Future<void> clear() async {
    final f = _file;
    if (f == null) return;
    try {
      await _sink?.flush();
      await _sink?.close();
      await f.writeAsString('');
      _sink = f.openWrite(mode: FileMode.append);
      log('===== log cleared: ${DateTime.now().toIso8601String()} =====');
    } catch (e) {
      // ignore: avoid_print
      print('[FileLogger] clear failed: $e');
    }
  }
}
