// The live QR camera for the scanner (mobile_scanner, QR codes only).
//
// Owner: W1-D (pairing + computers UI).

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../app/di/di.dart';
import 'pair_widgets.dart';

/// The camera view used by the scanner. Tests override it with a fake.
class QrCameraView extends Held<QrCameraBuilder> {
  const QrCameraView(super.it);
}

Widget mobileScannerCamera(
  BuildContext context, {
  required ValueChanged<String> onCode,
  required ValueChanged<QrCameraError> onError,
}) => _MobileScannerCamera(onCode: onCode, onError: onError);

class _MobileScannerCamera extends StatefulWidget {
  const _MobileScannerCamera({required this.onCode, required this.onError});

  final ValueChanged<String> onCode;
  final ValueChanged<QrCameraError> onError;

  @override
  State<_MobileScannerCamera> createState() => _MobileScannerCameraState();
}

class _MobileScannerCameraState extends State<_MobileScannerCamera> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _errored = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _detect(BarcodeCapture capture) {
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw != null && raw.isNotEmpty) {
        widget.onCode(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
    controller: _controller,
    onDetect: _detect,
    errorBuilder: (context, error) {
      if (!_errored) {
        _errored = true;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => widget.onError(
            QrCameraError(
              permissionDenied: error.errorCode == MobileScannerErrorCode.permissionDenied,
              message: error.errorDetails?.message ?? error.errorCode.name,
            ),
          ),
        );
      }
      return const ColoredBox(color: Colors.black);
    },
  );
}

void registerPairingQrCamera(Deps deps) {
  deps.lazy<QrCameraView>((deps) => QrCameraView(mobileScannerCamera));
}
