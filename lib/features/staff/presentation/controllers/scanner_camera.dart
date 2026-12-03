import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

abstract interface class ScannerCamera {
  Stream<List<String?>> get codes;
  Widget preview();
  Future<void> start();
  Future<void> stop();
  Future<void> dispose();
}

final scannerCameraFactoryProvider =
    Provider<ScannerCamera Function()>((_) => NativeScannerCamera.new);

class NativeScannerCamera implements ScannerCamera {
  final controller = MobileScannerController(
      autoStart: false,
      formats: const [BarcodeFormat.qrCode],
      detectionSpeed: DetectionSpeed.noDuplicates);
  @override
  Stream<List<String?>> get codes => controller.barcodes
      .map((c) => c.barcodes.map((b) => b.rawValue).toList());
  @override
  Widget preview() => MobileScanner(
      controller: controller,
      errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black));
  @override
  Future<void> start() async {
    await controller.start();
    if (controller.value.error != null) throw controller.value.error!;
  }

  @override
  Future<void> stop() => controller.stop();
  @override
  Future<void> dispose() => controller.dispose();
}
