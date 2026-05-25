import 'package:flutter_local_llm/core/enums/download_phase_enum.dart';
import 'package:flutter_local_llm/core/extensions/download_phase_ext.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ============================================================
// download_state_manager.dart  [NEW FILE — justified below]
//
// WHY THIS FILE EXISTS:
//   The original DownloadService had zero persistence — every app
//   restart wiped all download state. Crash recovery for the STT
//   extraction phase was impossible. Rather than bloating the
//   service (which already owns background_downloader), this small
//   class owns SharedPreferences exclusively for the download system.
//
//   One class, one responsibility: read/write download state to disk.
//   Nothing in the app touches SharedPreferences for downloads except here.
// ============================================================

// ── Manager class ──────────────────────────────────────────────
class DownloadStateService {
  DownloadStateService(this._prefs);

  final SharedPreferences _prefs;

  // ── STT ──────────────────────────────────────────────────────

  DownloadPhase get sttPhase =>
      DownloadPhaseX.fromStored(_prefs.getString(_Keys.sttPhase));
  double get sttProgress => _prefs.getDouble(_Keys.sttProgress) ?? 0.0;

  Future<void> saveSttPhase(DownloadPhase phase) =>
      _prefs.setString(_Keys.sttPhase, phase.storedName);
  Future<void> saveSttProgress(double p) =>
      _prefs.setDouble(_Keys.sttProgress, p);

  // ── STT crash sentinel ───────────────────────────────────────
  //
  // Set BEFORE extraction begins.  Cleared AFTER extraction succeeds.
  // If the app dies mid-extraction, this flag remains set on next launch,
  // allowing recoverSttIfNeeded() to detect the interrupted state.

  bool get wasExtractionInterrupted =>
      _prefs.getBool(_Keys.sttProcessingStarted) ?? false;

  Future<void> markExtractionStarted() =>
      _prefs.setBool(_Keys.sttProcessingStarted, true);

  Future<void> markExtractionCompleted() =>
      _prefs.remove(_Keys.sttProcessingStarted);

  // ── LLM – main file ──────────────────────────────────────────

  DownloadPhase get llmMainPhase =>
      DownloadPhaseX.fromStored(_prefs.getString(_Keys.llmMainPhase));
  double get llmMainProgress => _prefs.getDouble(_Keys.llmMainProgress) ?? 0.0;

  Future<void> saveLlmMainPhase(DownloadPhase phase) =>
      _prefs.setString(_Keys.llmMainPhase, phase.storedName);
  Future<void> saveLlmMainProgress(double p) =>
      _prefs.setDouble(_Keys.llmMainProgress, p);

  // ── LLM – vision file ────────────────────────────────────────

  DownloadPhase get llmVisionPhase =>
      DownloadPhaseX.fromStored(_prefs.getString(_Keys.llmVisionPhase));
  double get llmVisionProgress =>
      _prefs.getDouble(_Keys.llmVisionProgress) ?? 0.0;

  Future<void> saveLlmVisionPhase(DownloadPhase phase) =>
      _prefs.setString(_Keys.llmVisionPhase, phase.storedName);
  Future<void> saveLlmVisionProgress(double p) =>
      _prefs.setDouble(_Keys.llmVisionProgress, p);

  // ── Reset helpers (used on cancel / delete) ──────────────────

  Future<void> resetStt() => Future.wait([
        _prefs.remove(_Keys.sttPhase),
        _prefs.remove(_Keys.sttProgress),
        _prefs.remove(_Keys.sttProcessingStarted),
      ]);

  Future<void> resetLlm() => Future.wait([
        _prefs.remove(_Keys.llmMainPhase),
        _prefs.remove(_Keys.llmMainProgress),
        _prefs.remove(_Keys.llmVisionPhase),
        _prefs.remove(_Keys.llmVisionProgress),
      ]);
}

// ── Key catalogue ──────────────────────────────────────────────
// All keys are namespaced with 'dl_' to prevent future collisions.
class _Keys {
  static const sttPhase = 'dl_stt_phase';
  static const sttProgress = 'dl_stt_progress';
  static const sttProcessingStarted =
      'dl_stt_processing_started'; // crash sentinel
  static const llmMainPhase = 'dl_llm_main_phase';
  static const llmMainProgress = 'dl_llm_main_progress';
  static const llmVisionPhase = 'dl_llm_vision_phase';
  static const llmVisionProgress = 'dl_llm_vision_progress';
}
