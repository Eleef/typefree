import 'package:flutter/material.dart';
import 'package:mobile/app/dependencies.dart';
import 'package:mobile/app/router.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/features/speech_input/speech_session_controller.dart';
import 'package:mobile/features/speech_input/speech_session_state.dart';
import 'package:mobile/l10n/app_localizations.dart';

const _mobileGreen = Color(0xFF12B886);
const _mobileGreenDark = Color(0xFF07966E);
const _mobileInk = Color(0xFF121826);
const _mobileMuted = Color(0xFF687C7A);
const _mobileLine = Color(0xFFD8E7E2);

class SpeechInputScreen extends StatefulWidget {
  const SpeechInputScreen({super.key, required this.dependencies});

  final AppDependencies dependencies;

  @override
  State<SpeechInputScreen> createState() => _SpeechInputScreenState();
}

class _SpeechInputScreenState extends State<SpeechInputScreen>
    with WidgetsBindingObserver {
  late final SpeechSessionController _controller =
      widget.dependencies.speechSessionController;
  final TextEditingController _textController = TextEditingController();
  bool _syncingEditor = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _controller.updateLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _controller.updateLocale(Localizations.localeOf(context));
    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF8),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([
            _controller,
            widget.dependencies.localeController,
          ]),
          builder: (context, _) {
            final state = _controller.state;
            _syncEditor(state);

            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                    children: [
                      _PrototypeHeader(
                        state: state,
                        onOpenSettings: () {
                          Navigator.of(context).pushNamed(AppRoutes.settings);
                        },
                      ),
                      const SizedBox(height: 12),
                      _PrototypeConnectionCard(state: state),
                      const SizedBox(height: 18),
                      _PrototypeMicButton(
                        state: state,
                        onPrimaryAction: _controller.handlePrimaryAction,
                      ),
                      const SizedBox(height: 10),
                      _PrototypeTextCard(
                        state: state,
                        controller: _textController,
                        onControllerChanged: _handleUnifiedEditingChanged,
                      ),
                      const SizedBox(height: 8),
                      _PrototypeSyncButton(
                        state: state,
                        onSyncNow: _controller.syncCurrentTextNow,
                      ),
                      if (_shouldShowInlineRecovery(state)) ...[
                        const SizedBox(height: 12),
                        _InlineRecoveryCard(
                          state: state,
                          onRetry: _controller.retryCurrentText,
                        ),
                      ],
                      if (state.reviewBeforeSend &&
                          state.showConfirmationCard) ...[
                        const SizedBox(height: 12),
                        _ReviewModeCard(
                          state: state,
                          onCandidateChanged: _controller.updateUnifiedText,
                          onBeginEditing: _controller.beginCandidateEditing,
                          onCancelEditing: _controller.cancelCandidateEditing,
                          onConfirmCandidate: _controller.confirmCandidate,
                          onSendConfirmed: _controller.sendConfirmedCandidate,
                          onRetrySend: _controller.retrySendCandidate,
                          onRequestDiscard: _controller.requestDiscardCandidate,
                          onCancelDiscard: _controller.cancelDiscardCandidate,
                          onDiscardCandidate: _controller.discardCandidate,
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: _PrototypeBottomNav(
                    currentIndex: 0,
                    onPairing: () {
                      Navigator.of(context).pushNamed(AppRoutes.pairing);
                    },
                    onSettings: () {
                      Navigator.of(context).pushNamed(AppRoutes.settings);
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _syncEditor(SpeechSessionState state) {
    final nextText = state.unifiedText;
    if (_textController.text == nextText) {
      return;
    }

    _syncingEditor = true;
    _textController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    _syncingEditor = false;
  }

  void _handleUnifiedEditingChanged() {
    if (_syncingEditor) {
      return;
    }
    _controller.updateUnifiedEditingValue(_textController.value);
  }

  bool _shouldShowInlineRecovery(SpeechSessionState state) {
    if (state.hasSendFailure || state.sendStage == SpeechSendStage.delivered) {
      return true;
    }
    return state.bridgeConnection.status == BridgeConnectionStatus.failed;
  }
}

class _PrototypeHeader extends StatelessWidget {
  const _PrototypeHeader({required this.state, required this.onOpenSettings});

  final SpeechSessionState state;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Row(
      children: [
        Expanded(
          child: Text(
            l10n.appTitle,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: _mobileInk,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.2,
            ),
          ),
        ),
        IconButton(
          onPressed: onOpenSettings,
          tooltip: l10n.openSettings,
          icon: const Icon(Icons.settings_outlined, color: _mobileInk),
        ),
      ],
    );
  }
}

class _PrototypeConnectionCard extends StatelessWidget {
  const _PrototypeConnectionCard({required this.state});

  final SpeechSessionState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isConnected =
        state.bridgeConnection.status == BridgeConnectionStatus.connected;
    final pcName = state.bridgeConnection.pcName ?? 'Windows';
    final endpoint = state.bridgeConnection.endpoint?.host ?? '';

    return _PrototypeCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: isConnected
                  ? const Color(0xFF20C95A)
                  : const Color(0xFFFFB020),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isConnected
                      ? l10n.bridgeStatusConnected
                      : _connectionLabel(l10n),
                  style: const TextStyle(
                    color: _mobileInk,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  endpoint.isEmpty ? pcName : '$pcName ($endpoint)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _mobileMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  state.sendStage == SpeechSendStage.delivered
                      ? l10n.statusLastSync
                      : state.bridgeConnection.note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF8A9A98),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.wifi_rounded, color: _mobileGreen, size: 20),
        ],
      ),
    );
  }

  String _connectionLabel(AppLocalizations l10n) {
    return switch (state.bridgeConnection.status) {
      BridgeConnectionStatus.connecting => l10n.bridgeStatusConnecting,
      BridgeConnectionStatus.failed => l10n.bridgeStatusFailed,
      BridgeConnectionStatus.unpaired => l10n.bridgeStatusUnpaired,
      BridgeConnectionStatus.connected => l10n.bridgeStatusConnected,
    };
  }
}

class _PrototypeMicButton extends StatelessWidget {
  const _PrototypeMicButton({
    required this.state,
    required this.onPrimaryAction,
  });

  final SpeechSessionState state;
  final Future<void> Function() onPrimaryAction;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final listening = state.status == SpeechSessionStatus.listening;

    return Column(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: listening
                  ? const [Color(0xFFE45F4F), Color(0xFFB7352A)]
                  : const [_mobileGreen, _mobileGreenDark],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x5512B886),
                blurRadius: 24,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: SizedBox(
            width: 98,
            height: 98,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: state.primaryActionEnabled ? onPrimaryAction : null,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      listening ? Icons.stop_rounded : Icons.mic_rounded,
                      color: Colors.white,
                      size: 36,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      listening ? l10n.actionStopVoice : '按住说话',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 9),
        Text(
          listening ? '松开停止' : _voiceHint(l10n),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _mobileMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  String _voiceHint(AppLocalizations l10n) {
    return switch (state.status) {
      SpeechSessionStatus.permissionRequired ||
      SpeechSessionStatus.unavailable ||
      SpeechSessionStatus.recoverableError ||
      SpeechSessionStatus.failure => state.message,
      SpeechSessionStatus.finalizing => l10n.voiceInputHelperFinalizing,
      _ => l10n.voiceInputHelperDefault,
    };
  }
}

class _PrototypeTextCard extends StatelessWidget {
  const _PrototypeTextCard({
    required this.state,
    required this.controller,
    required this.onControllerChanged,
  });

  final SpeechSessionState state;
  final TextEditingController controller;
  final VoidCallback onControllerChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return _PrototypeCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 9),
      child: Column(
        children: [
          TextField(
            controller: controller,
            onChanged: (_) => onControllerChanged(),
            minLines: 3,
            maxLines: 5,
            decoration: InputDecoration(
              hintText: '在此输入或粘贴文本...',
              hintStyle: const TextStyle(color: Color(0xFF9AA8A5)),
              border: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.zero,
            ),
            style: const TextStyle(
              color: _mobileInk,
              fontSize: 14,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  state.reviewBeforeSend
                      ? l10n.textHelperReviewMode
                      : '稳定的文本将自动同步到 PC',
                  style: const TextStyle(
                    color: Color(0xFF6C817D),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${controller.text.length}/2000',
                style: const TextStyle(color: Color(0xFF8EA09D), fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PrototypeSyncButton extends StatelessWidget {
  const _PrototypeSyncButton({required this.state, required this.onSyncNow});

  final SpeechSessionState state;
  final Future<void> Function() onSyncNow;

  @override
  Widget build(BuildContext context) {
    final canSync =
        state.hasSendableText &&
        state.bridgeConnection.status == BridgeConnectionStatus.connected &&
        state.sendStage != SpeechSendStage.sending;

    return SizedBox(
      height: 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: canSync ? _mobileGreen : const Color(0xFFBFD8D0),
          borderRadius: BorderRadius.circular(12),
          boxShadow: canSync
              ? const [
                  BoxShadow(
                    color: Color(0x3312B886),
                    blurRadius: 12,
                    offset: Offset(0, 6),
                  ),
                ]
              : const [],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: canSync ? onSyncNow : null,
            borderRadius: BorderRadius.circular(12),
            splashColor: Colors.white.withValues(alpha: 0.12),
            highlightColor: Colors.white.withValues(alpha: 0.08),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.near_me_rounded,
                  size: 19,
                  color: canSync ? Colors.white : const Color(0xFF829491),
                ),
                const SizedBox(width: 8),
                Text(
                  '发送 / 同步到 Windows',
                  style: TextStyle(
                    color: canSync ? Colors.white : const Color(0xFF829491),
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PrototypeBottomNav extends StatelessWidget {
  const _PrototypeBottomNav({
    required this.currentIndex,
    required this.onPairing,
    required this.onSettings,
  });

  final int currentIndex;
  final VoidCallback onPairing;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return _PrototypeCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: _BottomNavItem(
              icon: Icons.keyboard_voice_rounded,
              label: '输入',
              active: currentIndex == 0,
              onTap: () {},
            ),
          ),
          Expanded(
            child: _BottomNavItem(
              icon: Icons.qr_code_scanner_rounded,
              label: '配对',
              active: false,
              onTap: onPairing,
            ),
          ),
          Expanded(
            child: _BottomNavItem(
              icon: Icons.settings_outlined,
              label: '设置',
              active: false,
              onTap: onSettings,
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = active ? _mobileGreen : const Color(0xFF8A9997);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 21),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrototypeCard extends StatelessWidget {
  const _PrototypeCard({required this.child, required this.padding});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _mobileLine),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _InlineRecoveryCard extends StatelessWidget {
  const _InlineRecoveryCard({required this.state, required this.onRetry});

  final SpeechSessionState state;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final showRetry = state.hasSendFailure && state.hasSendableText;
    final title = switch (state.sendStage) {
      SpeechSendStage.delivered => l10n.statusLastSync,
      SpeechSendStage.idle => l10n.statusConnection,
      _ => l10n.statusRecovery,
    };
    final detail = state.sendStage == SpeechSendStage.idle
        ? state.bridgeConnection.note
        : state.sendMessage;

    return _PrototypeCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: _mobileInk,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: const TextStyle(
                    color: _mobileMuted,
                    height: 1.3,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (showRetry)
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l10n.retrySync),
            ),
        ],
      ),
    );
  }
}

class _ReviewModeCard extends StatelessWidget {
  const _ReviewModeCard({
    required this.state,
    required this.onCandidateChanged,
    required this.onBeginEditing,
    required this.onCancelEditing,
    required this.onConfirmCandidate,
    required this.onSendConfirmed,
    required this.onRetrySend,
    required this.onRequestDiscard,
    required this.onCancelDiscard,
    required this.onDiscardCandidate,
  });

  final SpeechSessionState state;
  final ValueChanged<String> onCandidateChanged;
  final VoidCallback onBeginEditing;
  final VoidCallback onCancelEditing;
  final VoidCallback onConfirmCandidate;
  final Future<void> Function() onSendConfirmed;
  final Future<void> Function() onRetrySend;
  final VoidCallback onRequestDiscard;
  final VoidCallback onCancelDiscard;
  final VoidCallback onDiscardCandidate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final title = switch (state.confirmationStage) {
      SpeechConfirmationStage.confirmed => l10n.reviewReadyTitle,
      SpeechConfirmationStage.discardConfirmation => l10n.reviewDiscardTitle,
      SpeechConfirmationStage.editing => l10n.reviewEditTitle,
      _ => l10n.reviewDefaultTitle,
    };

    return _PrototypeCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: _mobileInk,
              fontWeight: FontWeight.w900,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            state.message,
            style: const TextStyle(
              color: _mobileMuted,
              height: 1.45,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller:
                TextEditingController(text: state.activeCandidateTranscript)
                  ..selection = TextSelection.collapsed(
                    offset: state.activeCandidateTranscript.length,
                  ),
            onChanged: state.isEditingCandidate ? onCandidateChanged : null,
            minLines: 3,
            maxLines: 6,
            readOnly: !state.isEditingCandidate,
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFFF6FAF8),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _mobileLine),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!state.isEditingCandidate &&
                  !state.isCandidateConfirmed &&
                  !state.isAwaitingDiscardConfirmation)
                FilledButton(
                  onPressed: state.canConfirmCandidate
                      ? onConfirmCandidate
                      : null,
                  child: Text(l10n.reviewConfirm),
                ),
              if (!state.isEditingCandidate &&
                  !state.isAwaitingDiscardConfirmation)
                OutlinedButton(
                  onPressed: onBeginEditing,
                  child: Text(l10n.reviewEdit),
                ),
              if (state.isEditingCandidate)
                OutlinedButton(
                  onPressed: onCancelEditing,
                  child: Text(l10n.reviewCancelEdit),
                ),
              if (state.isCandidateConfirmed &&
                  state.sendStage != SpeechSendStage.sending &&
                  state.sendStage != SpeechSendStage.delivered)
                FilledButton(
                  onPressed: onSendConfirmed,
                  child: Text(l10n.reviewSyncNow),
                ),
              if (state.canRetrySend)
                FilledButton(
                  onPressed: onRetrySend,
                  child: Text(l10n.reviewRetry),
                ),
              if (!state.isAwaitingDiscardConfirmation)
                OutlinedButton(
                  onPressed: onRequestDiscard,
                  child: Text(l10n.reviewDiscard),
                ),
              if (state.isAwaitingDiscardConfirmation) ...[
                FilledButton(
                  onPressed: onDiscardCandidate,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFBE4C42),
                  ),
                  child: Text(l10n.reviewDiscardText),
                ),
                OutlinedButton(
                  onPressed: onCancelDiscard,
                  child: Text(l10n.reviewKeepText),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
