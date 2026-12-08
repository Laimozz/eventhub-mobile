import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/admin_withdrawals_repository_impl.dart';
import '../../domain/models/admin_withdrawal.dart';
import 'admin_withdrawals_controller.dart';

final adminWithdrawalDetailProvider = FutureProvider.autoDispose
    .family<AdminWithdrawal?, int>((ref, id) => withdrawalRead(
        ref, () => ref.read(adminWithdrawalsRepositoryProvider).detail(id)));
