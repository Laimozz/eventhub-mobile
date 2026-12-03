import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:eventhub_mobile/core/utils/qr_payload_parser.dart';
import '../test/support/scanner_fixtures.dart' show qaCode;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'native decoder reads rendered EH QR and identifies legacy UUID; no backend',
      (tester) async {
    final scanner = MobileScannerController(autoStart: false);
    addTearDown(scanner.dispose);
    for (final (text, kind) in [
      (qaCode, QrPayloadKind.ticketCode),
      ('01234567-89ab-cdef-0123-456789abcdef', QrPayloadKind.legacyWebToken)
    ]) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawRect(
            const Rect.fromLTWH(0, 0, 512, 512), Paint()..color = Colors.white)
        ..translate(32, 32);
      QrPainter(
              data: text,
              version: QrVersions.auto,
              eyeStyle: const QrEyeStyle(color: Colors.black),
              dataModuleStyle: const QrDataModuleStyle(color: Colors.black))
          .paint(canvas, const Size(448, 448));
      final picture = recorder.endRecording();
      final image = await picture.toImage(512, 512);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File(
          '${(await getTemporaryDirectory()).path}/task019-qr-${kind.name}.png');
      try {
        await file.writeAsBytes(png!.buffer.asUint8List());
        final capture = await scanner.analyzeImage(file.path);
        expect(capture?.barcodes.map((b) => b.rawValue), contains(text));
        expect(
            QrPayloadParser.classify(capture!.barcodes.first.rawValue), kind);
      } finally {
        await file.delete();
        image.dispose();
        picture.dispose();
      }
    }
  });
}
