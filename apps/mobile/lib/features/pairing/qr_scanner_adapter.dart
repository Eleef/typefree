import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

typedef PairingScannerBuilder =
    Widget Function({
      required ValueChanged<String> onValueDetected,
      bool enabled,
    });

Widget defaultPairingScannerBuilder({
  required ValueChanged<String> onValueDetected,
  bool enabled = true,
}) {
  return QrScannerAdapter(onValueDetected: onValueDetected, enabled: enabled);
}

class QrScannerAdapter extends StatefulWidget {
  const QrScannerAdapter({
    super.key,
    required this.onValueDetected,
    this.enabled = true,
  });

  final ValueChanged<String> onValueDetected;
  final bool enabled;

  @override
  State<QrScannerAdapter> createState() => _QrScannerAdapterState();
}

class _QrScannerAdapterState extends State<QrScannerAdapter> {
  late final MobileScannerController _controller = MobileScannerController(
    autoStart: true,
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
  );
  bool _detectionLocked = false;

  @override
  void didUpdateWidget(covariant QrScannerAdapter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled == oldWidget.enabled) {
      return;
    }
    if (widget.enabled) {
      _detectionLocked = false;
      _controller.start();
      return;
    }
    _detectionLocked = true;
    _controller.stop();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xFF08191E)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: _handleCapture,
              placeholderBuilder: (_) =>
                  const ColoredBox(color: Color(0xFF08191E)),
              errorBuilder: (context, error) {
                return _ScannerMessage(
                  title: 'Camera access is required',
                  message:
                      error.errorDetails?.message ??
                      'Enable camera access to scan the desktop QR code.',
                );
              },
              overlayBuilder: (context, constraints) {
                return _ScannerOverlay(size: constraints.biggest);
              },
            ),
            const Positioned(
              left: 18,
              right: 18,
              bottom: 18,
              child: _ScannerCaption(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleCapture(BarcodeCapture capture) {
    if (!widget.enabled || _detectionLocked) {
      return;
    }

    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.isNotEmpty) {
        _detectionLocked = true;
        _controller.stop();
        widget.onValueDetected(value);
        return;
      }
    }
  }
}

class _ScannerOverlay extends StatelessWidget {
  const _ScannerOverlay({required this.size});

  final Size size;

  @override
  Widget build(BuildContext context) {
    final cutoutWidth = size.width * 0.72;
    final cutoutHeight = size.height * 0.54;

    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF0B2A31).withValues(alpha: 0.18),
                  const Color(0xFF041216).withValues(alpha: 0.48),
                ],
              ),
            ),
          ),
        ),
        Center(
          child: Container(
            width: cutoutWidth,
            height: cutoutHeight,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: const Color(0xFF93E8C4), width: 2),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF93E8C4).withValues(alpha: 0.18),
                  blurRadius: 28,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ScannerCaption extends StatelessWidget {
  const _ScannerCaption();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xCC08191E),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x663C6C76)),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Text(
          'Scan the QR code shown by the Windows tray app. The phone will only continue if the desktop TLS pin matches.',
          style: TextStyle(color: Color(0xFFF3FBFA), height: 1.45),
        ),
      ),
    );
  }
}

class _ScannerMessage extends StatelessWidget {
  const _ScannerMessage({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF08191E),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.camera_alt_outlined,
                size: 42,
                color: Color(0xFFF3FBFA),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: const Color(0xFFF3FBFA),
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: const Color(0xFFC6DEDD),
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
