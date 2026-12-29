import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

import '../core/i18n.dart';
import '../core/qr_link.dart';

/// Inascan QR ya POKEA kisha inarudisha OTP (Navigator.pop).
/// Android: picha za moja kwa moja. Windows: inapiga picha kwa vipindi.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  CameraController? _camera;
  String? _error;
  bool _decoding = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    CameraController? c;
    try {
      final all = await availableCameras();
      if (all.isEmpty) throw CameraException('none', 'no camera');
      final cam = all.firstWhere((d) => d.lensDirection == CameraLensDirection.back,
          orElse: () => all.first);
      c = CameraController(cam, ResolutionPreset.high, enableAudio: false);
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _camera = c);
      if (c.supportsImageStreaming()) {
        await c.startImageStream(_onFrame);
      } else {
        unawaited(_snapLoop(c));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = tr(
            'Kamera haipatikani au ruhusa imekataliwa. Rudi nyuma na uandike OTP.'));
      }
    }
  }

  /// Plane ya kwanza (Y) ni picha ya kijivu: inatosha kusoma QR.
  void _onFrame(CameraImage frame) {
    if (_decoding || _done) return;
    _decoding = true;
    final plane = frame.planes.first;
    final step = (frame.width / 640).ceil();
    final w = frame.width ~/ step, h = frame.height ~/ step;
    final px = Int32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = plane.bytes[y * step * plane.bytesPerRow + x * step];
        px[y * w + x] = 0xFF000000 | (v << 16) | (v << 8) | v;
      }
    }
    _decode(w, h, px);
    Future<void>.delayed(const Duration(milliseconds: 150), () => _decoding = false);
  }

  Future<void> _snapLoop(CameraController c) async {
    while (mounted && !_done) {
      try {
        final file = await c.takePicture();
        var photo = img.decodeImage(await file.readAsBytes());
        unawaited(File(file.path).delete());
        if (photo != null) {
          if (photo.width > 800) photo = img.copyResize(photo, width: 800);
          final px = Int32List(photo.width * photo.height);
          var i = 0;
          for (final p in photo) {
            px[i++] = 0xFF000000 |
                (p.r.toInt() << 16) |
                (p.g.toInt() << 8) |
                p.b.toInt();
          }
          _decode(photo.width, photo.height, px);
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  void _decode(int w, int h, Int32List px) {
    try {
      final source = RGBLuminanceSource(w, h, px);
      final text = QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source))).text;
      final otp = otpFromQr(text);
      if (otp != null && !_done && mounted) {
        _done = true;
        Navigator.of(context).pop(otp);
      }
    } catch (_) {
      // Hakuna QR kwenye picha hii.
    }
  }

  @override
  void dispose() {
    _done = true;
    _camera?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _camera;
    return Scaffold(
      appBar: AppBar(title: Text(tr('SCAN QR'))),
      body: SafeArea(
        child: Center(
          child: _error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_error!, textAlign: TextAlign.center),
                )
              : c == null
                  ? const CircularProgressIndicator()
                  : Column(
                      children: [
                        Expanded(child: Center(child: CameraPreview(c))),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(tr('Elekeza kamera kwenye QR ya kifaa cha POKEA'),
                              textAlign: TextAlign.center),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}
