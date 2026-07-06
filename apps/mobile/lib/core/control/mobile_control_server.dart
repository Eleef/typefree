import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mobile/core/control/mobile_automation_controller.dart';

const String _automationEnabledDefine = 'VOICEINPUTBRIDGE_AUTOMATION_SERVER';
const String _automationPortDefine = 'VOICEINPUTBRIDGE_AUTOMATION_PORT';
const int _defaultAutomationPort = 38901;

class MobileControlServer {
  MobileControlServer({
    required MobileAutomationController controller,
    bool? enabledOverride,
    int? portOverride,
  }) : _controller = controller,
       _enabledOverride = enabledOverride,
       _portOverride = portOverride;

  final MobileAutomationController _controller;
  final bool? _enabledOverride;
  final int? _portOverride;
  Future<void>? _startFuture;
  HttpServer? _server;

  bool get isEnabled =>
      _enabledOverride ?? const bool.fromEnvironment(_automationEnabledDefine);

  int get port {
    if (_portOverride != null) {
      return _portOverride;
    }
    const rawPort = String.fromEnvironment(
      _automationPortDefine,
      defaultValue: '38901',
    );
    return int.tryParse(rawPort) ?? _defaultAutomationPort;
  }

  int get boundPort => _server?.port ?? port;

  void startIfEnabled() {
    if (!isEnabled || _startFuture != null) {
      return;
    }
    final future = _start();
    _startFuture = future;
    unawaited(
      future.catchError((Object error, StackTrace stackTrace) {
        if (identical(_startFuture, future)) {
          _startFuture = null;
        }
      }),
    );
  }

  Future<void> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server = server;
    server.listen(
      (request) {
        unawaited(_handleRequest(request));
      },
      onDone: () {
        if (identical(_server, server)) {
          _server = null;
          _startFuture = null;
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (identical(_server, server)) {
          _server = null;
          _startFuture = null;
        }
      },
      cancelOnError: false,
    );
  }

  Future<void> close() async {
    final server = _server;
    _server = null;
    _startFuture = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      switch ('${request.method} ${request.uri.path}') {
        case 'GET /health':
          await _writeJson(request.response, HttpStatus.ok, <String, Object?>{
            'status': 'ok',
            'surface': 'mobile-control',
            'connection': _connectionStateJson(),
          });
          return;
        case 'GET /speech/state':
          await _writeJson(request.response, HttpStatus.ok, <String, Object?>{
            'status': 'ok',
            'speech': _controller.snapshotSpeechState(),
          });
          return;
        case 'POST /speech/simulate-final':
          final payload = await _readJsonObject(request);
          final text = payload['text'];
          if (text is! String || text.trim().isEmpty) {
            await _writeError(
              request.response,
              HttpStatus.badRequest,
              'speech simulate-final expects a non-empty text field',
            );
            return;
          }
          await _controller.simulateFinalTranscript(text);
          await _writeJson(request.response, HttpStatus.ok, <String, Object?>{
            'status': 'staged',
            'candidate': text.trim(),
            'speech': _controller.snapshotSpeechState(),
          });
          return;
        case 'POST /speech/confirm-send':
          final result = await _controller.confirmAndSendCandidate();
          await _writeJson(request.response, HttpStatus.ok, <String, Object?>{
            'issue': result.issue.name,
            'request_id': result.requestId,
            'message': result.message,
            'attempts': result.attempts,
            'retryable': result.retryable,
            'pc_name': result.pcName,
            'request_seq': result.requestSeq,
            'ack_seq': result.ackSeq,
            'remote_code': result.remoteCode?.value,
            'speech': _controller.snapshotSpeechState(),
          });
          return;
        case 'POST /pairing/submit-qr':
          final rawBody = await utf8.decoder.bind(request).join();
          final receipt = await _controller.submitQrPayloadJson(rawBody);
          await _writeJson(request.response, HttpStatus.ok, <String, Object?>{
            'pc_name': receipt.pcName,
            'endpoint': receipt.endpoint.toString(),
            'requested_at': receipt.requestedAt.toIso8601String(),
          });
          return;
        case 'POST /pairing/restore':
          await _controller.restoreTrustedSession();
          await _writeJson(request.response, HttpStatus.ok, <String, Object?>{
            'connection': _connectionStateJson(),
          });
          return;
        case 'POST /pairing/clear':
          await _controller.clearPendingPairing();
          await _writeJson(request.response, HttpStatus.ok, <String, Object?>{
            'status': 'cleared',
            'connection': _connectionStateJson(),
          });
          return;
        case 'POST /bridge/send-text':
          final payload = await _readJsonObject(request);
          final text = payload['text'];
          if (text is! String || text.trim().isEmpty) {
            await _writeError(
              request.response,
              HttpStatus.badRequest,
              'bridge send-text expects a non-empty text field',
            );
            return;
          }
          final result = await _controller.sendText(text);
          await _writeJson(request.response, HttpStatus.ok, <String, Object?>{
            'issue': result.issue.name,
            'request_id': result.requestId,
            'message': result.message,
            'attempts': result.attempts,
            'retryable': result.retryable,
            'pc_name': result.pcName,
            'request_seq': result.requestSeq,
            'ack_seq': result.ackSeq,
            'remote_code': result.remoteCode?.value,
          });
          return;
        default:
          await _writeError(
            request.response,
            HttpStatus.notFound,
            'mobile control route not found',
          );
          return;
      }
    } catch (error) {
      await _writeError(
        request.response,
        HttpStatus.badRequest,
        error.toString(),
      );
    }
  }

  Map<String, Object?> _connectionStateJson() {
    final state = _controller.connectionState;
    return <String, Object?>{
      'status': state.status.name,
      'note': state.note,
      'pc_name': state.pcName,
      'endpoint': state.endpoint?.toString(),
      'session_id': state.sessionId,
      'last_ack_seq': state.lastAckSeq,
      'recovery_action': state.recoveryAction,
      'remote_code': state.remoteCode?.value,
    };
  }

  Future<Map<String, Object?>> _readJsonObject(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('request body must be a JSON object');
    }
    return decoded;
  }

  Future<void> _writeError(HttpResponse response, int status, String message) {
    return _writeJson(response, status, <String, Object?>{'error': message});
  }

  Future<void> _writeJson(
    HttpResponse response,
    int status,
    Map<String, Object?> payload,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(payload));
    await response.close();
  }
}
