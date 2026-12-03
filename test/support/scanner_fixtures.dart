import 'dart:async';
import 'package:flutter/material.dart';
import 'package:eventhub_mobile/features/staff/presentation/controllers/scanner_camera.dart';
import 'package:eventhub_mobile/features/staff/domain/models/staff_check_in_result.dart';

const qaCode = 'EH0123456789abcdef0123456789abcdef';
Map<String, dynamic> checkInJson({String code = qaCode}) => {
      'success': true,
      'message': 'Soát vé thành công',
      'ticketId': 71,
      'ticketCode': code,
      'attendeeName': 'QA Attendee',
      'ticketType': 'QA General',
      'checkedInAt': '2026-11-27T10:00:00'
    };
StaffCheckInResult checkInResult({String code = qaCode}) =>
    StaffCheckInResult.fromJson(checkInJson(code: code));

class FakeScannerCamera implements ScannerCamera {
  final stream = StreamController<List<String?>>.broadcast(sync: true);
  int starts = 0, stops = 0, disposals = 0;
  Object? error;
  Completer<void>? starting;
  @override
  Stream<List<String?>> get codes => stream.stream;
  @override
  Widget preview() => const ColoredBox(
      color: Colors.black,
      child: Center(
          child: Text('MOCK CAMERA', style: TextStyle(color: Colors.white))));
  @override
  Future<void> start() async {
    starts++;
    if (starting != null) await starting!.future;
    if (error != null) throw error!;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> dispose() async {
    disposals++;
    await stream.close();
  }
}
