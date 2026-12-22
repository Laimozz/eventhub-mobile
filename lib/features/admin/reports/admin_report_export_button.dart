import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/errors/exceptions.dart';
import '../../../core/network/api_client.dart';

typedef ReportShare = Future<ShareResult> Function(
    Uint8List bytes, String filename, Rect? origin);
final adminReportShareProvider = Provider<ReportShare>(
    (ref) => (bytes, filename, origin) => Share.shareXFiles([
          XFile.fromData(bytes,
              mimeType:
                  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
        ], fileNameOverrides: [
          filename
        ], subject: 'Báo cáo EventHub', sharePositionOrigin: origin));

const reportStatuses = <String, Map<String, String>>{
  'overview': {},
  'withdrawals': {
    'PENDING': 'Chờ duyệt',
    'APPROVED': 'Đã duyệt',
    'REJECTED': 'Bị từ chối',
    'CANCELLED': 'Đã hủy'
  },
  'refunds': {
    'NOT_CREATED': 'Chưa tạo khoản hoàn',
    'WAITING': 'Chờ hoàn',
    'QUEUED': 'Đã xếp hàng',
    'PROCESSING': 'Đang hoàn',
    'COMPLETED': 'Đã hoàn',
    'FAILED': 'Thất bại',
    'RECONCILIATION': 'Cần đối soát'
  },
};

class AdminReportExportButton extends StatelessWidget {
  const AdminReportExportButton(
      {super.key, required this.type, this.status, this.eventId});
  final String type;
  final String? status;
  final int? eventId;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        icon: const Icon(Icons.file_download_outlined),
        label:
            Text(type == 'refunds' ? 'Xuất đối soát hoàn tiền' : 'Xuất Excel'),
        onPressed: () => showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (_) => _ReportDialog(
                type: type, initialStatus: status, eventId: eventId)),
      );
}

class _ReportDialog extends ConsumerStatefulWidget {
  const _ReportDialog({required this.type, this.initialStatus, this.eventId});
  final String type;
  final String? initialStatus;
  final int? eventId;
  @override
  ConsumerState<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends ConsumerState<_ReportDialog> {
  late final DateTime today;
  late DateTime from, to;
  String? status;
  bool busy = false;
  String? error, notice;
  CancelToken? token;
  final eventController = TextEditingController();
  final day = DateFormat('yyyy-MM-dd');

  @override
  void initState() {
    super.initState();
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    today = DateTime(now.year, now.month, now.day);
    from = DateTime(today.year, today.month);
    to = today;
    status = widget.initialStatus;
    eventController.text = widget.eventId?.toString() ?? '';
  }

  @override
  void dispose() {
    token?.cancel();
    eventController.dispose();
    super.dispose();
  }

  Future<void> pick(bool start) async {
    final value = await showDatePicker(
        context: context,
        initialDate: start ? from : to,
        firstDate: DateTime(2000),
        lastDate: today);
    if (!mounted || value == null) return;
    setState(() {
      if (start) {
        from = value;
      } else {
        to = value;
      }
    });
  }

  void preset(bool previous) => setState(() {
        to = previous ? DateTime(today.year, today.month, 0) : today;
        from = DateTime(to.year, to.month);
      });
  Future<void> export() async {
    if (busy) return;
    if (from.isAfter(to) || to.difference(from).inDays > 365) {
      setState(() => error = 'Chọn khoảng ngày hợp lệ, tối đa 366 ngày.');
      return;
    }
    final eventText = eventController.text.trim();
    final eventId = int.tryParse(eventText);
    if (widget.type == 'refunds' &&
        eventText.isNotEmpty &&
        (eventId == null || eventId <= 0 || eventId > 2147483647)) {
      setState(() => error = 'Mã sự kiện phải là số nguyên dương hợp lệ.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    token = CancelToken();
    try {
      final response = await ref.read(apiClientProvider).request<List<int>>(
          '/api/admin/reports/${widget.type}/export',
          queryParameters: {
            'from': day.format(from),
            'to': day.format(to),
            if (status != null) 'status': status,
            if (widget.type == 'refunds' && eventId != null) 'eventId': eventId
          },
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(minutes: 2),
          headers: {
            'Accept':
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
          },
          cancelToken: token);
      if (!mounted) return;
      final bytes = response.data;
      if (bytes == null ||
          bytes.length < 4 ||
          bytes[0] != 0x50 ||
          bytes[1] != 0x4b) {
        throw const FormatException('Invalid Excel response');
      }
      final box = context.findRenderObject() as RenderBox?;
      final filename =
          'eventhub-${widget.type}-${day.format(from)}-${day.format(to)}.xlsx';
      final result = await ref.read(adminReportShareProvider)(
          Uint8List.fromList(bytes),
          filename,
          box == null ? null : box.localToGlobal(Offset.zero) & box.size);
      if (mounted) {
        setState(() => notice = result.status == ShareResultStatus.dismissed
            ? 'Đã đóng bảng chia sẻ. Bạn có thể xuất lại để lưu file.'
            : 'Đã tạo file Excel. Dùng bảng chia sẻ của thiết bị để lưu hoặc mở file.');
      }
    } catch (cause) {
      if (mounted && token?.isCancelled != true) {
        setState(() => error = switch (cause) {
              ServerException(status: 400, :final message) => message,
              ServerException(status: 404) =>
                'Không có dữ liệu phù hợp hoặc không tìm thấy sự kiện đã hủy.',
              ServerException(status: 401) =>
                'Phiên đã hết hạn. Vui lòng đăng nhập lại.',
              ServerException(status: 403) =>
                'Bạn không có quyền xuất báo cáo.',
              _ => 'Không thể xuất hoặc chia sẻ báo cáo. Vui lòng thử lại.',
            });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: AlertDialog(
          title: const Text('Xuất báo cáo Excel'),
          content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    Text(switch (widget.type) {
                      'overview' => 'Tổng quan hệ thống · 5 sheet',
                      'withdrawals' => 'Yêu cầu rút tiền',
                      _ => 'Đối soát hoàn tiền · Sự kiện đã hủy'
                    }),
                    const SizedBox(height: 16),
                    Wrap(spacing: 8, children: [
                      TextButton(
                          onPressed: busy ? null : () => preset(false),
                          child: const Text('Tháng này')),
                      TextButton(
                          onPressed: busy ? null : () => preset(true),
                          child: const Text('Tháng trước'))
                    ]),
                    const SizedBox(height: 8),
                    OutlinedButton(
                        onPressed: busy ? null : () => pick(true),
                        child: Text('Từ ngày: ${day.format(from)}')),
                    const SizedBox(height: 8),
                    OutlinedButton(
                        onPressed: busy ? null : () => pick(false),
                        child: Text('Đến ngày: ${day.format(to)}')),
                    const SizedBox(height: 16),
                    if (widget.type != 'overview')
                      DropdownButtonFormField<String>(
                          initialValue: status ?? '',
                          decoration:
                              const InputDecoration(labelText: 'Trạng thái'),
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('Tất cả')),
                            for (final entry
                                in reportStatuses[widget.type]!.entries)
                              DropdownMenuItem(
                                  value: entry.key, child: Text(entry.value))
                          ],
                          onChanged: busy
                              ? null
                              : (value) => setState(
                                  () => status = value == '' ? null : value)),
                    if (widget.type == 'refunds')
                      TextField(
                          controller: eventController,
                          enabled: !busy && widget.eventId == null,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Mã sự kiện (tùy chọn)',
                              hintText:
                                  'Để trống để xuất tất cả sự kiện đã hủy')),
                    const SizedBox(height: 12),
                    Text(widget.type == 'withdrawals'
                        ? 'Lọc theo ngày yêu cầu; số tài khoản được che bớt.'
                        : widget.type == 'refunds'
                            ? 'Lọc theo ngày thanh toán. Trạng thái hoàn tại lúc xuất; gồm cả khoản chưa tạo hồ sơ hoàn.'
                            : 'Thanh toán và hoàn theo ngày phát sinh. Phí chưa đảo của thanh toán trong kỳ; số dư, số lượng và trạng thái là số hiện tại.'),
                    const SizedBox(height: 8),
                    const Text(
                        'Xuất toàn bộ kết quả theo bộ lọc, tối đa 50.000 dòng mỗi sheet và 366 ngày. Múi giờ GMT+7.'),
                    if (busy)
                      const Padding(
                          padding: EdgeInsets.all(12),
                          child: LinearProgressIndicator()),
                    if (error != null)
                      Semantics(
                          liveRegion: true,
                          child: Text(error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error))),
                    if (notice != null)
                      Semantics(liveRegion: true, child: Text(notice!)),
                  ]))),
          actions: [
            TextButton(
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Đóng')),
            FilledButton(
                onPressed: busy ? null : export,
                child: Text(busy ? 'Đang xuất…' : 'Xuất và lưu/chia sẻ'))
          ]));
}
