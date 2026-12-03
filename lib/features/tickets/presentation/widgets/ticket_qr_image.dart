import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../app/theme/app_colors.dart';
import '../../domain/models/electronic_ticket.dart';
import '../controllers/my_tickets_controller.dart';

/// Only an eligible backend-issued EH code is encoded. Version3/M fits the
/// 34 ASCII bytes;29 modules plus a four-module white quiet zone on each side.
class TicketQrImage extends ConsumerStatefulWidget {
  const TicketQrImage({super.key, required this.ticket, this.enlarged = false});
  final ElectronicTicket ticket;
  final bool enlarged;
  static const inlineSize = 160.0, enlargedSize = 280.0;
  @override
  ConsumerState<TicketQrImage> createState() => _TicketQrImageState();
}

class _TicketQrImageState extends ConsumerState<TicketQrImage> {
  Timer? _expiry;
  bool _expired = false;
  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    _expiry?.cancel();
    final remaining =
        widget.ticket.event.endTime.difference(ref.read(ticketClockProvider)());
    _expired = remaining <= Duration.zero;
    if (!_expired) {
      _expiry = Timer(remaining, () {
        if (mounted) setState(() => _expired = true);
      });
    }
  }

  @override
  void didUpdateWidget(covariant TicketQrImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_expired ||
        !widget.ticket.eligibleAt(ref.watch(ticketClockProvider)())) {
      return const Text(
          'Không thể hiển thị mã check-in. Hãy làm mới trạng thái vé.');
    }
    return LayoutBuilder(builder: (_, constraints) {
      final size = math.min(
          constraints.maxWidth,
          widget.enlarged
              ? TicketQrImage.enlargedSize
              : TicketQrImage.inlineSize);
      return Center(
          child: QrImageView(
              data: widget.ticket.ticketCode!,
              version: 3,
              errorCorrectionLevel: QrErrorCorrectLevel.M,
              size: size,
              padding: EdgeInsets.all(size * 4 / 37),
              backgroundColor: AppColors.surfaceContainerLowest,
              eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square, color: AppColors.onSurface),
              dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: AppColors.onSurface),
              semanticsLabel: 'Mã QR soát vé riêng tư',
              errorStateBuilder: (_, __) =>
                  const Text('Không thể tạo mã QR cho vé này.')));
    });
  }
}
