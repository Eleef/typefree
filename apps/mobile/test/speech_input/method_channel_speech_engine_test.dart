import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/services/speech_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel('voiceinputbridge/speech_engine');
  const eventChannelName = 'voiceinputbridge/speech_engine_events';
  const eventMethodChannel = MethodChannel(eventChannelName);
  const eventChannel = EventChannel(eventChannelName);
  const codec = StandardMethodCodec();

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> methodCalls;
  late MethodChannelSpeechEngine engine;

  setUp(() {
    methodCalls = <MethodCall>[];
    engine = MethodChannelSpeechEngine(
      methodChannel: methodChannel,
      eventChannel: eventChannel,
    );
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(methodChannel, null);
    messenger.setMockMethodCallHandler(eventMethodChannel, null);
    await engine.dispose();
  });

  test('parses inspectAvailability payload from the native bridge', () async {
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      methodCalls.add(call);
      return <String, Object?>{
        'permission_status': 'permanently_denied',
        'recognizer_available': true,
        'supports_on_device': false,
        'selected_mode': 'network_backed',
        'availability_note': 'Android blocked microphone access in settings.',
      };
    });

    final availability = await engine.inspectAvailability();

    expect(methodCalls.single.method, 'inspectAvailability');
    expect(
      availability.permissionStatus,
      SpeechPermissionStatus.permanentlyDenied,
    );
    expect(availability.recognizerAvailable, isTrue);
    expect(availability.supportsOnDevice, isFalse);
    expect(availability.selectedMode, SpeechRecognizerMode.networkBacked);
    expect(availability.note, 'Android blocked microphone access in settings.');
  });

  test('invokes the native settings jump through the method channel', () async {
    messenger.setMockMethodCallHandler(methodChannel, (call) async {
      methodCalls.add(call);
      return null;
    });

    await engine.openApplicationSettings();

    expect(methodCalls.single.method, 'openApplicationSettings');
  });

  test('parses partial transcript events from the event channel', () async {
    messenger.setMockMethodCallHandler(eventMethodChannel, (call) async {
      methodCalls.add(call);
      return null;
    });

    final eventFuture = engine.events.firstWhere(
      (event) => event.type == SpeechEngineEventType.partialResult,
    );
    await Future<void>.delayed(Duration.zero);

    unawaited(
      messenger.handlePlatformMessage(
        eventChannelName,
        codec.encodeSuccessEnvelope(<String, Object?>{
          'type': 'listening_started',
          'event_name': 'partial_transcript',
          'partial_text': 'hello wor',
          'preview_text': 'hello wor',
          'session_id': 7,
          'is_terminal': false,
          'note': 'Partial preview updated.',
        }),
        (_) {},
      ),
    );

    final event = await eventFuture;

    expect(methodCalls.first.method, 'listen');
    expect(event.type, SpeechEngineEventType.partialResult);
    expect(event.transcriptText, 'hello wor');
    expect(event.previewText, 'hello wor');
    expect(event.sessionId, 7);
    expect(event.isTerminal, isFalse);
    expect(event.note, 'Partial preview updated.');
  });

  test('parses final transcript events from the event channel', () async {
    messenger.setMockMethodCallHandler(eventMethodChannel, (call) async {
      methodCalls.add(call);
      return null;
    });

    final eventFuture = engine.events.firstWhere(
      (event) => event.type == SpeechEngineEventType.finalResult,
    );
    await Future<void>.delayed(Duration.zero);

    unawaited(
      messenger.handlePlatformMessage(
        eventChannelName,
        codec.encodeSuccessEnvelope(<String, Object?>{
          'type': 'listening_stopped',
          'event_name': 'final_transcript',
          'final_text': 'hello world',
          'preview_text': 'hello world',
          'stop_reason': 'end_of_speech',
          'is_terminal': true,
          'note': 'Final transcript ready.',
        }),
        (_) {},
      ),
    );

    final event = await eventFuture;

    expect(methodCalls.first.method, 'listen');
    expect(event.type, SpeechEngineEventType.finalResult);
    expect(event.transcriptText, 'hello world');
    expect(event.previewText, 'hello world');
    expect(event.stopReason, 'end_of_speech');
    expect(event.isTerminal, isTrue);
    expect(event.note, 'Final transcript ready.');
  });

  test('parses finalizing events from the event channel', () async {
    messenger.setMockMethodCallHandler(eventMethodChannel, (call) async {
      methodCalls.add(call);
      return null;
    });

    final eventFuture = engine.events.firstWhere(
      (event) => event.type == SpeechEngineEventType.finalizing,
    );
    await Future<void>.delayed(Duration.zero);

    unawaited(
      messenger.handlePlatformMessage(
        eventChannelName,
        codec.encodeSuccessEnvelope(<String, Object?>{
          'type': 'listening_started',
          'event_name': 'finalizing',
          'stop_reason': 'user_stopped',
          'preview_text': 'hello wor',
          'timeout_ms': 4000,
          'note': 'Speech recognition is finalizing.',
        }),
        (_) {},
      ),
    );

    final event = await eventFuture;

    expect(methodCalls.first.method, 'listen');
    expect(event.type, SpeechEngineEventType.finalizing);
    expect(event.stopReason, 'user_stopped');
    expect(event.previewText, 'hello wor');
    expect(event.note, 'Speech recognition is finalizing.');
  });

  test('parses recognizer_error events from the event channel', () async {
    messenger.setMockMethodCallHandler(eventMethodChannel, (call) async {
      methodCalls.add(call);
      return null;
    });

    final eventFuture = engine.events.firstWhere(
      (event) => event.type == SpeechEngineEventType.recognizerError,
    );
    await Future<void>.delayed(Duration.zero);

    unawaited(
      messenger.handlePlatformMessage(
        eventChannelName,
        codec.encodeSuccessEnvelope(<String, Object?>{
          'type': 'recognizer_error',
          'event_name': 'recognizer_error',
          'error_code': 'network',
          'stop_reason': 'error',
          'is_terminal': true,
          'note': 'The system recognizer reported a network failure.',
        }),
        (_) {},
      ),
    );

    final event = await eventFuture;

    expect(methodCalls.first.method, 'listen');
    expect(event.type, SpeechEngineEventType.recognizerError);
    expect(event.errorCode, 'network');
    expect(event.stopReason, 'error');
    expect(event.isTerminal, isTrue);
    expect(event.note, 'The system recognizer reported a network failure.');
  });
}
