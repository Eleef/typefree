import 'package:flutter/material.dart';
import 'package:mobile/app/dependencies.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/features/pairing/pairing_controller.dart';
import 'package:mobile/l10n/app_localizations.dart';

const _pairGreen = Color(0xFF12B886);
const _pairGreenDark = Color(0xFF07966E);
const _pairInk = Color(0xFF111827);
const _pairMuted = Color(0xFF607572);
const _pairLine = Color(0xFFD8E7E2);

class PairingScreen extends StatefulWidget {
  const PairingScreen({super.key, required this.dependencies});

  final AppDependencies dependencies;

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  late final PairingController _controller =
      widget.dependencies.pairingController;
  bool _autoReturnQueued = false;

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
            final l10n = AppLocalizations.of(context);
            final stage = _controller.stage;
            _queueAutoReturnIfNeeded(stage);

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              children: [
                _PairingTopBar(title: l10n.pairingHeaderTitle),
                const SizedBox(height: 12),
                _PairingHeadline(l10n: l10n),
                const SizedBox(height: 12),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: stage == PairingStage.scanning
                      ? _ScannerFrame(
                          key: const ValueKey('pairing-scanner'),
                          child: widget.dependencies.pairingScannerBuilder(
                            onValueDetected: _controller.handleScan,
                            enabled: _controller.isScannerEnabled,
                          ),
                        )
                      : _StatusFrame(
                          key: ValueKey<String>('pairing-status-${stage.name}'),
                          title: _statusTitle(l10n),
                          message: _statusMessage(l10n),
                          stage: stage,
                        ),
                ),
                const SizedBox(height: 12),
                _NetworkHintCard(l10n: l10n),
                const SizedBox(height: 12),
                _StatusSummaryCard(
                  controller: _controller,
                  l10n: l10n,
                  onRetry: _controller.restartScanning,
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _controller.restartScanning,
                  child: Text(
                    l10n.text('pairingManualIpLink'),
                    style: const TextStyle(
                      color: _pairGreenDark,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _queueAutoReturnIfNeeded(PairingStage stage) {
    if (_autoReturnQueued || stage != PairingStage.paired) {
      return;
    }
    _autoReturnQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) {
        return;
      }
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.maybePop();
      }
    });
  }

  String _statusTitle(AppLocalizations l10n) {
    return switch (_controller.stage) {
      PairingStage.scanning => l10n.pairingStageScanning,
      PairingStage.validating => l10n.pairingStageValidating,
      PairingStage.connecting => l10n.pairingStageConnecting,
      PairingStage.waitingApproval => l10n.pairingStageWaitingApproval,
      PairingStage.paired => l10n.pairingStagePaired,
      PairingStage.failure =>
        _controller.failure?.title ?? l10n.pairingStageFailure,
    };
  }

  String _statusMessage(AppLocalizations l10n) {
    return switch (_controller.stage) {
      PairingStage.scanning => l10n.pairingStatusScanningBody,
      PairingStage.validating => l10n.pairingStatusValidatingBody,
      PairingStage.connecting => l10n.pairingStatusConnectingBody,
      PairingStage.waitingApproval => l10n.pairingStatusWaitingApprovalBody,
      PairingStage.paired => l10n.pairingStatusPairedBody,
      PairingStage.failure =>
        _controller.failure?.message ?? l10n.pairingStageFailure,
    };
  }
}

class _PairingTopBar extends StatelessWidget {
  const _PairingTopBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_rounded, color: _pairInk),
        ),
        Expanded(
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: _pairInk,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        const SizedBox(width: 48),
      ],
    );
  }
}

class _PairingHeadline extends StatelessWidget {
  const _PairingHeadline({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          l10n.scannerBody,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _pairMuted,
            height: 1.35,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _ScannerFrame extends StatelessWidget {
  const _ScannerFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1.08,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF29333D), Color(0xFF454E59)],
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 24,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Opacity(opacity: 0.36, child: child),
              ),
            ),
            Positioned.fill(
              child: CustomPaint(painter: _ScannerFramePainter()),
            ),
            Center(
              child: Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 18,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.qr_code_2_rounded,
                  color: _pairInk,
                  size: 68,
                ),
              ),
            ),
            const Positioned(
              left: 34,
              right: 34,
              top: 0,
              bottom: 0,
              child: Center(
                child: Divider(color: _pairGreen, thickness: 3, height: 3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusFrame extends StatelessWidget {
  const _StatusFrame({
    super.key,
    required this.title,
    required this.message,
    required this.stage,
  });

  final String title;
  final String message;
  final PairingStage stage;

  @override
  Widget build(BuildContext context) {
    return _PairingCard(
      child: Column(
        children: [
          Icon(_stageIcon, color: _stageColor, size: 52),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _pairInk,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _pairMuted,
              height: 1.45,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  IconData get _stageIcon {
    return switch (stage) {
      PairingStage.validating || PairingStage.connecting => Icons.sync_rounded,
      PairingStage.waitingApproval => Icons.hourglass_bottom_rounded,
      PairingStage.paired => Icons.verified_user_rounded,
      PairingStage.failure => Icons.error_outline_rounded,
      PairingStage.scanning => Icons.qr_code_scanner_rounded,
    };
  }

  Color get _stageColor {
    return switch (stage) {
      PairingStage.failure => const Color(0xFFCE3D35),
      PairingStage.waitingApproval => const Color(0xFFF59E0B),
      _ => _pairGreen,
    };
  }
}

class _NetworkHintCard extends StatelessWidget {
  const _NetworkHintCard({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return _PairingCard(
      compact: true,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFE9F7F3),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.phonelink_lock_rounded, color: _pairGreen),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l10n.text('pairingSameLanHint'),
              style: const TextStyle(
                color: _pairMuted,
                height: 1.35,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusSummaryCard extends StatelessWidget {
  const _StatusSummaryCard({
    required this.controller,
    required this.l10n,
    required this.onRetry,
  });

  final PairingController controller;
  final AppLocalizations l10n;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final bridgeState = controller.bridgeState;
    final badgeLabel = switch (bridgeState.status) {
      BridgeConnectionStatus.connected => l10n.bridgeConnected,
      BridgeConnectionStatus.connecting => l10n.bridgeConnecting,
      BridgeConnectionStatus.failed => l10n.bridgeFailed,
      BridgeConnectionStatus.unpaired => l10n.bridgeUnpaired,
    };

    return _PairingCard(
      compact: true,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  badgeLabel,
                  style: const TextStyle(
                    color: _pairInk,
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  bridgeState.pcName ?? controller.currentPcLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _pairMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: onRetry,
            child: Text(l10n.pairingActionRetryQr),
          ),
        ],
      ),
    );
  }
}

class _PairingCard extends StatelessWidget {
  const _PairingCard({required this.child, this.compact = false});

  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _pairLine),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(padding: EdgeInsets.all(compact ? 14 : 20), child: child),
    );
  }
}

class _ScannerFramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _pairGreen
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const inset = 18.0;
    const length = 26.0;

    canvas.drawLine(
      const Offset(inset, inset),
      const Offset(inset + length, inset),
      paint,
    );
    canvas.drawLine(
      const Offset(inset, inset),
      const Offset(inset, inset + length),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - inset, inset),
      Offset(size.width - inset - length, inset),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - inset, inset),
      Offset(size.width - inset, inset + length),
      paint,
    );
    canvas.drawLine(
      Offset(inset, size.height - inset),
      Offset(inset + length, size.height - inset),
      paint,
    );
    canvas.drawLine(
      Offset(inset, size.height - inset),
      Offset(inset, size.height - inset - length),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - inset, size.height - inset),
      Offset(size.width - inset - length, size.height - inset),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - inset, size.height - inset),
      Offset(size.width - inset, size.height - inset - length),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
