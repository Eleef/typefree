import 'package:flutter/foundation.dart';

@immutable
class TranscriptSnapshot {
  const TranscriptSnapshot({
    this.partialTranscript = '',
    this.finalTranscript = '',
  });

  final String partialTranscript;
  final String finalTranscript;

  bool get hasPartialTranscript => partialTranscript.isNotEmpty;
  bool get hasFinalTranscript => finalTranscript.isNotEmpty;
  bool get hasDraft => hasPartialTranscript || hasFinalTranscript;

  TranscriptSnapshot copyWith({
    String? partialTranscript,
    String? finalTranscript,
    bool clearPartialTranscript = false,
    bool clearFinalTranscript = false,
  }) {
    return TranscriptSnapshot(
      partialTranscript: clearPartialTranscript
          ? ''
          : partialTranscript ?? this.partialTranscript,
      finalTranscript: clearFinalTranscript
          ? ''
          : finalTranscript ?? this.finalTranscript,
    );
  }
}

class TranscriptComposer {
  TranscriptSnapshot _snapshot = const TranscriptSnapshot();

  TranscriptSnapshot get snapshot => _snapshot;

  void reset() {
    _snapshot = const TranscriptSnapshot();
  }

  void applyPartial(String transcript) {
    final normalized = _normalize(transcript);
    _snapshot = _snapshot.copyWith(
      partialTranscript: normalized,
      clearPartialTranscript: normalized.isEmpty,
    );
  }

  void applyFinal(String transcript) {
    final normalized = _normalize(transcript);
    if (normalized.isEmpty) {
      return;
    }

    _snapshot = _snapshot.copyWith(
      finalTranscript: normalized,
      clearPartialTranscript: true,
    );
  }

  void clearPartial() {
    _snapshot = _snapshot.copyWith(clearPartialTranscript: true);
  }

  String _normalize(String transcript) {
    return transcript.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
