import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/providers.dart';
import '../../core/services/speech_recognition_service_service.dart';

enum VoiceInputStatus { idle, modelMissing, initializing, listening, error }

class VoiceInputState {
  const VoiceInputState({
    this.status = VoiceInputStatus.idle,
    this.transcript = '',
    this.errorMessage,
  });

  final VoiceInputStatus status;
  final String transcript;
  final String? errorMessage;

  VoiceInputState copyWith({
    VoiceInputStatus? status,
    String? transcript,
    String? errorMessage,
    bool clearError = false,
  }) =>
      VoiceInputState(
        status: status ?? this.status,
        transcript: transcript ?? this.transcript,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      );
}

class VoiceInputController extends StateNotifier<VoiceInputState> {
  VoiceInputController(this._stt) : super(const VoiceInputState());

  final SpeechRecognitionService _stt;
  StreamSubscription<String>? _textSub;

  Future<void> start() async {
    if (state.status == VoiceInputStatus.listening) return;

    final ready = await _stt.isModelReady();
    if (!ready) {
      state = state.copyWith(status: VoiceInputStatus.modelMissing);
      return;
    }

    state = state.copyWith(
      status: VoiceInputStatus.initializing,
      transcript: '',
      clearError: true,
    );

    try {
      if (!_stt.isInitialized) {
        await _stt.initialize();
      }
      _stt.clearText();
      _textSub?.cancel();
      _textSub = _stt.textStream.listen((text) {
        state = state.copyWith(transcript: text);
      });

      final started = await _stt.startRecording();
      if (!started) {
        state = state.copyWith(
          status: VoiceInputStatus.error,
          errorMessage: 'Microphone permission denied',
        );
        return;
      }

      state = state.copyWith(status: VoiceInputStatus.listening);
    } catch (e) {
      state = state.copyWith(
        status: VoiceInputStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  /// Stops recording. Returns the final transcript so the caller can use it.
  Future<String> stop() async {
    if (state.status != VoiceInputStatus.listening) {
      return state.transcript;
    }
    try {
      await _stt.stopRecording();
    } catch (_) {}
    final finalText = state.transcript;
    state = state.copyWith(status: VoiceInputStatus.idle);
    return finalText;
  }

  Future<void> cancel() async {
    if (state.status == VoiceInputStatus.listening) {
      try {
        await _stt.stopRecording();
      } catch (_) {}
    }
    state = const VoiceInputState();
  }

  @override
  void dispose() {
    _textSub?.cancel();
    super.dispose();
  }
}

final voiceInputControllerProvider =
    StateNotifierProvider.autoDispose<VoiceInputController, VoiceInputState>(
        (ref) {
  return VoiceInputController(ref.watch(speechRecognitionServiceProvider));
});
