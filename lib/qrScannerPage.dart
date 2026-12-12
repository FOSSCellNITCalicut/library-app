import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:library_nitc/models/kiosk_qr_payload.dart';
import 'package:library_nitc/theme/app_colors.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Full-screen camera that scans the QR code shown on the library kiosk and
/// displays the decoded payload.
class QrScannerPage extends StatefulWidget {
  const QrScannerPage({super.key});

  @override
  State<QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<QrScannerPage> {
  // The kiosk replaces its code every few seconds, so decoding has to be quick:
  // look for QR codes only and analyse every frame. The payload makes a dense
  // code, which Android's default 640x480 analysis struggles to resolve.
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.unrestricted,
    cameraResolution: const Size(1280, 720),
    autoZoom: true,
  );

  KioskQrPayload? _payload;
  bool _showInvalidHint = false;
  Timer? _hintTimer;

  @override
  void dispose() {
    _hintTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    // Frames already in flight can still arrive after a successful scan.
    if (_payload != null) return;

    for (final barcode in capture.barcodes) {
      final text = barcode.rawValue;
      if (text == null) continue;
      try {
        _onScanned(KioskQrPayload.parse(text));
        return;
      } on FormatException {
        _flagInvalidCode();
      }
    }
  }

  void _onScanned(KioskQrPayload payload) {
    if (kDebugMode) {
      debugPrint('[QR SCAN] ${jsonEncode(payload.toJson())}');
    }
    HapticFeedback.mediumImpact();
    _hintTimer?.cancel();
    setState(() {
      _payload = payload;
      _showInvalidHint = false;
    });
    unawaited(_controller.pause());
  }

  void _flagInvalidCode() {
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _showInvalidHint = false);
    });
    if (!_showInvalidHint) setState(() => _showInvalidHint = true);
  }

  void _scanAgain() {
    setState(() => _payload = null);
    unawaited(_controller.start());
  }

  @override
  Widget build(BuildContext context) {
    final payload = _payload;

    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        centerTitle: true,
        title: const Text('Scan kiosk QR'),
        actions: [_TorchButton(controller: _controller)],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            // Don't restart the camera behind a result when the app resumes.
            useAppLifecycleState: payload == null,
            errorBuilder: (context, error) =>
                _CameraError(error: error, onRetry: _controller.start),
            // Only a guide for the user: the whole frame is scanned.
            overlayBuilder: (context, constraints) => payload == null
                ? _AimOverlay(showInvalidHint: _showInvalidHint)
                : const SizedBox.shrink(),
          ),
          if (payload != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: ScanResultPanel(
                payload: payload,
                onScanAgain: _scanAgain,
                onDone: () => Navigator.of(context).pop(),
              ),
            ),
        ],
      ),
    );
  }
}

class _TorchButton extends StatelessWidget {
  final MobileScannerController controller;
  const _TorchButton({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, state, _) {
        if (!state.isRunning || state.torchState == TorchState.unavailable) {
          return const SizedBox.shrink();
        }
        final on = state.torchState == TorchState.on;
        return IconButton(
          tooltip: on ? 'Turn flash off' : 'Turn flash on',
          onPressed: controller.toggleTorch,
          icon: Icon(on ? Icons.flash_on : Icons.flash_off),
        );
      },
    );
  }
}

class _AimOverlay extends StatelessWidget {
  final bool showInvalidHint;
  const _AimOverlay({required this.showInvalidHint});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 260,
            height: 260,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: showInvalidHint ? AppColors.unavailable : Colors.white,
                width: 3,
              ),
            ),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              showInvalidHint
                  ? 'This is not a library kiosk QR code'
                  : 'Point the camera at the QR code on the kiosk',
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraError extends StatelessWidget {
  final MobileScannerException error;
  final VoidCallback onRetry;
  const _CameraError({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final message = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'Camera access is needed to scan the kiosk QR code. Allow it, or turn it on in your phone settings.',
      MobileScannerErrorCode.unsupported =>
        'Scanning is not supported on this device.',
      _ => 'The camera could not be started.',
    };

    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, color: Colors.white, size: 56),
              const SizedBox(height: 16),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
              if (error.errorCode != MobileScannerErrorCode.unsupported) ...[
                const SizedBox(height: 24),
                FilledButton(onPressed: onRetry, child: const Text('Try again')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Every field of a scanned [KioskQrPayload], plus the payload as JSON.
class ScanResultPanel extends StatelessWidget {
  final KioskQrPayload payload;
  final VoidCallback onScanAgain;
  final VoidCallback onDone;

  const ScanResultPanel({
    super.key,
    required this.payload,
    required this.onScanAgain,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final issuedAt = DateFormat('dd MMM yyyy, HH:mm:ss').format(payload.issuedAtTime);

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      decoration: BoxDecoration(
        color: context.cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.check_circle, color: AppColors.available),
                        const SizedBox(width: 8),
                        Text(
                          'QR code scanned',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: context.cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _Field(label: 'Version', value: '${payload.version}'),
                    _Field(label: 'Reader ID', value: payload.readerId),
                    _Field(label: 'Issued at', value: '${payload.issuedAt}  ($issuedAt)'),
                    _Field(label: 'Nonce', value: payload.nonce),
                    _Field(label: 'Signature', value: payload.signature),
                    _FieldLabel('Items (${payload.items.length})'),
                    if (payload.items.isEmpty)
                      Text(
                        'No books on the kiosk',
                        style: TextStyle(color: context.cs.onSurfaceVariant),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final item in payload.items) Chip(label: Text(item)),
                        ],
                      ),
                    const SizedBox(height: 12),
                    const _FieldLabel('JSON'),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SelectableText(
                        const JsonEncoder.withIndent('  ').convert(payload.toJson()),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onScanAgain,
                      child: const Text('Scan again'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(onPressed: onDone, child: const Text('Done')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final String value;
  const _Field({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FieldLabel(label),
          SelectableText(value, style: TextStyle(color: context.cs.onSurface)),
        ],
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: context.cs.onSurfaceVariant,
        ),
      ),
    );
  }
}
