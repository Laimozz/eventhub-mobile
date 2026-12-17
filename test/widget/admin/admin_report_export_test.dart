import 'dart:async';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:eventhub_mobile/core/network/api_client.dart';
import 'package:eventhub_mobile/features/admin/reports/admin_report_export_button.dart';
import '../../unit/core/network_error_test.dart' show FakeAdapter, response;

void main() {
  Future<void> mount(WidgetTester t, FakeAdapter adapter, String type,
      {String? status,
      int? eventId,
      ReportShare? share,
      double textScale = 1}) async {
    final client = ApiClient(
        baseUrl: 'https://example.test',
        enableSession: false,
        cookieJar: CookieJar(),
        adapter: adapter);
    addTearDown(client.close);
    await t.pumpWidget(ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(client),
          if (share != null) adminReportShareProvider.overrideWithValue(share),
        ],
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!),
            home: Scaffold(
                body: AdminReportExportButton(
                    type: type, status: status, eventId: eventId)))));
    await t.tap(find.byType(OutlinedButton));
    await t.pumpAndSettle();
  }

  testWidgets(
      'exports bytes with filters, prevents duplicate requests, shares named xlsx',
      (t) async {
    final pending = Completer<ResponseBody>();
    final adapter = FakeAdapter((_) => pending.future);
    String? sharedName;
    List<int>? sharedBytes;
    await mount(t, adapter, 'withdrawals', status: 'PENDING',
        share: (bytes, filename, origin) async {
      sharedBytes = bytes;
      sharedName = filename;
      expect(origin, isNotNull);
      return const ShareResult('test', ShareResultStatus.success);
    });
    await t.tap(find.text('Xuất và lưu/chia sẻ'));
    await t.pump();
    for (var i = 0; i < 10 && adapter.requests.isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Đang xuất…'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(adapter.requests, hasLength(1));
    final request = adapter.requests.single;
    expect(request.method, 'GET');
    expect(request.path, '/api/admin/reports/withdrawals/export');
    expect(request.queryParameters['status'], 'PENDING');
    expect(request.queryParameters.containsKey('page'), isFalse);
    expect(request.responseType, ResponseType.bytes);
    pending.complete(ResponseBody.fromBytes([0x50, 0x4b, 3, 4], 200,
        headers: {
          Headers.contentTypeHeader: [
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
          ]
        }));
    await t.pumpAndSettle();
    expect(
        sharedName,
        matches(
            r'^eventhub-withdrawals-\d{4}-\d{2}-\d{2}-\d{4}-\d{2}-\d{2}\.xlsx$'));
    expect(sharedBytes, [0x50, 0x4b, 3, 4]);
    expect(find.textContaining('Đã tạo file Excel'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('refund export retains event id and displays empty-result errors',
      (t) async {
    final adapter = FakeAdapter(
        (_) async => response('{"message":"Không có dữ liệu"}', 404));
    await mount(t, adapter, 'refunds', eventId: 8);
    await t.tap(find.text('Xuất và lưu/chia sẻ'));
    await t.pumpAndSettle();
    expect(adapter.requests.single.queryParameters['eventId'], 8);
    expect(
        find.text(
            'Không có dữ liệu phù hợp hoặc không tìm thấy sự kiện đã hủy.'),
        findsOneWidget);
    expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNotNull);
  });

  testWidgets('rejects invalid optional event id without an HTTP call',
      (t) async {
    final adapter = FakeAdapter((_) async => response('{}', 200));
    await mount(t, adapter, 'refunds');
    await t.enterText(find.byType(TextField), '-1');
    await t.tap(find.text('Xuất và lưu/chia sẻ'));
    await t.pumpAndSettle();
    expect(find.text('Mã sự kiện phải là số nguyên dương hợp lệ.'),
        findsOneWidget);
    expect(adapter.requests, isEmpty);
  });

  testWidgets('dialog remains usable on narrow screens with large text',
      (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final adapter = FakeAdapter((_) async => response('{}', 404));
    await mount(t, adapter, 'overview', textScale: 1.6);
    expect(find.text('Xuất báo cáo Excel'), findsOneWidget);
    expect(find.text('Tổng quan hệ thống · 5 sheet'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Đóng'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
