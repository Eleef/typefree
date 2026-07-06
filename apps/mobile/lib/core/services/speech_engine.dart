import 'dart:async';

import 'package:flutter/services.dart';

enum SpeechPermissionStatus { granted, denied, permanentlyDenied }

enum SpeechRecognizerMode { onDevice, networkBacked }

enum SpeechEngineEventType {
  listeningStarted,
  partialResult,
  finalResult,
  finalizing,
  listeningStopped,
  recognizerError,
}

abstract final class SpeechEngineErrorCode {
  static const String permissionDenied = 'permission_denied';
  static const String permanentlyDenied = 'permanently_denied';
  static const String permissionRequestInProgress =
      'permission_request_in_progress';
  static const String recognizerUnavailable = 'recognizer_unavailable';
  static const String foregroundRequired = 'foreground_required';
  static const String settingsUnavailable = 'settings_unavailable';
  static const String recognizerRuntimeFailure = 'recognizer_runtime_failure';
  static const String bridgeRuntimeFailure = 'bridge_runtime_failure';
  static const String startContractInvalid = 'start_contract_invalid';
  static const String bridgeContractInvalid = 'bridge_contract_invalid';
  static const String eventContractInvalid = 'event_contract_invalid';

  static const List<String> knownValues = <String>[
    permissionDenied,
    permanentlyDenied,
    permissionRequestInProgress,
    recognizerUnavailable,
    foregroundRequired,
    settingsUnavailable,
    recognizerRuntimeFailure,
    bridgeRuntimeFailure,
    startContractInvalid,
    bridgeContractInvalid,
    eventContractInvalid,
  ];
}

abstract final class SpeechRecognizerErrorCode {
  static const String audio = 'audio';
  static const String client = 'client';
  static const String permission = 'permission';
  static const String network = 'network';
  static const String networkTimeout = 'network_timeout';
  static const String noMatch = 'no_match';
  static const String busy = 'busy';
  static const String server = 'server';
  static const String speechTimeout = 'speech_timeout';
  static const String unknown = 'unknown';

  static const List<String> knownValues = <String>[
    audio,
    client,
    permission,
    network,
    networkTimeout,
    noMatch,
    busy,
    server,
    speechTimeout,
    unknown,
  ];
}

class SpeechAvailability {
  const SpeechAvailability({
    required this.permissionStatus,
    required this.recognizerAvailable,
    required this.supportsOnDevice,
    required this.note,
    this.selectedMode,
  });

  final SpeechPermissionStatus permissionStatus;
  final bool recognizerAvailable;
  final bool supportsOnDevice;
  final SpeechRecognizerMode? selectedMode;
  final String note;
}

class SpeechStartReceipt {
  const SpeechStartReceipt({required this.modeUsed, required this.note});

  final SpeechRecognizerMode modeUsed;
  final String note;
}

class SpeechEngineEvent {
  const SpeechEngineEvent({
    required this.type,
    required this.note,
    this.modeUsed,
    this.errorCode,
    this.transcriptText,
    this.previewText,
    this.stopReason,
    this.sessionId,
    this.isTerminal = false,
  });

  final SpeechEngineEventType type;
  final SpeechRecognizerMode? modeUsed;
  final String note;
  final String? errorCode;
  final String? transcriptText;
  final String? previewText;
  final String? stopReason;
  final int? sessionId;
  final bool isTerminal;
}

class SpeechEngineException implements Exception {
  const SpeechEngineException({required this.code, required this.message});

  final String code;
  final String message;

  @override
  String toString() => 'SpeechEngineException($code): $message';
}

abstract interface class SpeechEngine {
  Stream<SpeechEngineEvent> get events;

  Future<SpeechAvailability> inspectAvailability();

  Future<SpeechPermissionStatus> requestMicrophonePermission();

  Future<void> openApplicationSettings();

  Future<SpeechStartReceipt> startForegroundRecognition();

  Future<void> stopRecognition();

  Future<void> dispose();
}

class MethodChannelSpeechEngine implements SpeechEngine {
  MethodChannelSpeechEngine({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ?? const MethodChannel(_methodChannelName),
       _eventChannel = eventChannel ?? const EventChannel(_eventChannelName);

  static const String _methodChannelName = 'voiceinputbridge/speech_engine';
  static const String _eventChannelName =
      'voiceinputbridge/speech_engine_events';

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  Stream<SpeechEngineEvent>? _events;

  @override
  Stream<SpeechEngineEvent> get events =>
      _events ??= _eventChannel.receiveBroadcastStream().map(_parseEvent);

  @override
  Future<SpeechAvailability> inspectAvailability() async {
    final raw = await _invokeMapMethod('inspectAvailability');
    return SpeechAvailability(
      permissionStatus: _parsePermissionStatus(raw['permission_status']),
      recognizerAvailable: raw['recognizer_available'] == true,
      supportsOnDevice: raw['supports_on_device'] == true,
      selectedMode: _parseRecognizerMode(raw['selected_mode']),
      note:
          raw['availability_note'] as String? ??
          'Speech availability could not be determined.',
    );
  }

  @override
  Future<SpeechPermissionStatus> requestMicrophonePermission() async {
    final raw = await _invokeMapMethod('requestMicrophonePermission');
    return _parsePermissionStatus(raw['permission_status']);
  }

  @override
  Future<void> openApplicationSettings() async {
    try {
      await _methodChannel.invokeMethod<void>('openApplicationSettings');
    } on PlatformException catch (error) {
      throw SpeechEngineException(
        code: error.code,
        message:
            error.message ??
            'Android settings could not be opened from the speech bridge.',
      );
    }
  }

  @override
  Future<SpeechStartReceipt> startForegroundRecognition() async {
    final raw = await _invokeMapMethod('startForegroundRecognition');
    final modeUsed = _parseRecognizerMode(raw['mode_used']);
    if (modeUsed == null) {
      throw const SpeechEngineException(
        code: SpeechEngineErrorCode.startContractInvalid,
        message: 'Speech bridge did not report the mode used.',
      );
    }

    return SpeechStartReceipt(
      modeUsed: modeUsed,
      note: raw['note'] as String? ?? 'Speech recognition started.',
    );
  }

  @override
  Future<void> stopRecognition() async {
    try {
      await _methodChannel.invokeMethod<void>('stopRecognition');
    } on PlatformException catch (error) {
      throw SpeechEngineException(
        code: error.code,
        message: error.message ?? 'Speech recognition could not be stopped.',
      );
    }
  }

  @override
  Future<void> dispose() async {}

  Future<Map<dynamic, dynamic>> _invokeMapMethod(String method) async {
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>(method);
      if (raw is Map<dynamic, dynamic>) {
        return raw;
      }
      throw const SpeechEngineException(
        code: SpeechEngineErrorCode.bridgeContractInvalid,
        message: 'Speech bridge returned an unexpected payload.',
      );
    } on PlatformException catch (error) {
      throw SpeechEngineException(
        code: error.code,
        message:
            error.message ??
            'Speech bridge call failed without a platform message.',
      );
    }
  }

  SpeechEngineEvent _parseEvent(dynamic raw) {
    if (raw is! Map<dynamic, dynamic>) {
      throw const SpeechEngineException(
        code: SpeechEngineErrorCode.eventContractInvalid,
        message: 'Speech bridge emitted an unexpected event payload.',
      );
    }

    final rawEventName =
        raw['event_name'] as String? ?? raw['type'] as String? ?? '';
    final type = switch (rawEventName) {
      'listening_started' => SpeechEngineEventType.listeningStarted,
      'partial_transcript' ||
      'partial_result' => SpeechEngineEventType.partialResult,
      'final_transcript' || 'final_result' => SpeechEngineEventType.finalResult,
      'finalizing' => SpeechEngineEventType.finalizing,
      'recognizer_error' => SpeechEngineEventType.recognizerError,
      _ => SpeechEngineEventType.listeningStopped,
    };

    return SpeechEngineEvent(
      type: type,
      modeUsed: _parseRecognizerMode(raw['mode_used']),
      note:
          raw['note'] as String? ??
          'Speech bridge emitted an event without a note.',
      errorCode: raw['error_code'] as String?,
      transcriptText: _resolveTranscriptText(raw, type),
      previewText: raw['preview_text'] as String?,
      stopReason: raw['stop_reason'] as String?,
      sessionId: (raw['session_id'] as num?)?.toInt(),
      isTerminal: raw['is_terminal'] == true,
    );
  }
}

String? _resolveTranscriptText(
  Map<dynamic, dynamic> raw,
  SpeechEngineEventType type,
) {
  final legacyTranscript = raw['transcript_text'] as String?;
  return switch (type) {
    SpeechEngineEventType.partialResult =>
      raw['partial_text'] as String? ??
          legacyTranscript ??
          raw['preview_text'] as String?,
    SpeechEngineEventType.finalResult =>
      raw['final_text'] as String? ??
          legacyTranscript ??
          raw['preview_text'] as String?,
    SpeechEngineEventType.finalizing ||
    SpeechEngineEventType.listeningStarted ||
    SpeechEngineEventType.listeningStopped ||
    SpeechEngineEventType.recognizerError => legacyTranscript,
  };
}

SpeechPermissionStatus _parsePermissionStatus(dynamic raw) {
  return switch (raw) {
    'granted' => SpeechPermissionStatus.granted,
    'permanently_denied' => SpeechPermissionStatus.permanentlyDenied,
    _ => SpeechPermissionStatus.denied,
  };
}

SpeechRecognizerMode? _parseRecognizerMode(dynamic raw) {
  return switch (raw) {
    'on_device' => SpeechRecognizerMode.onDevice,
    'network_backed' => SpeechRecognizerMode.networkBacked,
    _ => null,
  };
}
