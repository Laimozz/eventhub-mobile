import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../app/theme/app_spacing.dart';
import '../../../../../core/network/api_client.dart';
import '../../../../../core/widgets/app_button.dart';
import '../../../../../core/widgets/app_text_field.dart';
import '../../../../../core/widgets/confirmation_dialog.dart';
import '../../../../auth/domain/models/user_role.dart';
import '../../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/admin_category.dart';
import '../controllers/admin_categories_controller.dart';

class AdminCategoryForm extends ConsumerStatefulWidget {
  const AdminCategoryForm({super.key, this.source, this.deleting = false})
      : assert(!deleting || source != null);
  final AdminCategory? source;
  final bool deleting;
  @override
  ConsumerState<AdminCategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends ConsumerState<AdminCategoryForm>
    with WidgetsBindingObserver {
  late final TextEditingController name, description;
  late final int? owner, epoch;
  AdminCategory? source;
  final form = GlobalKey<FormState>();
  final edited = <String>{};
  bool confirming = false;
  @override
  void initState() {
    super.initState();
    source = widget.source;
    name = TextEditingController(text: source?.name ?? '');
    description = TextEditingController(text: source?.description ?? '');
    owner = ref.read(authControllerProvider).user?.id;
    epoch = ref.read(apiClientProvider).session?.epoch;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    name.clear();
    description.clear();
    name.dispose();
    description.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) setState(() => confirming = false);
  }

  Future<void> submit() async {
    final auth = ref.read(authControllerProvider);
    if (!confirming ||
        !auth.isAuthenticated ||
        auth.user?.id != owner ||
        auth.user?.role != UserRole.admin ||
        ref.read(apiClientProvider).session?.epoch != epoch) {
      return;
    }
    final action = ref.read(adminCategoryActionProvider.notifier);
    setState(() => confirming = false);
    if (widget.deleting) {
      await action.delete(source!);
    } else {
      await action.save(SaveAdminCategory(name.text, description.text),
          source: source);
    }
    if (!mounted) return;
    edited.clear();
    if (ref.read(adminCategoryActionProvider).phase ==
        CategoryActionPhase.confirmed) {
      Navigator.of(context).pop();
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final state = ref.watch(adminCategoryActionProvider),
        list = ref.watch(adminCategoriesProvider).asData?.value;
    final action = ref.read(adminCategoryActionProvider.notifier);
    if (!auth.isAuthenticated ||
        auth.user?.id != owner ||
        auth.user?.role != UserRole.admin ||
        ref.read(apiClientProvider).session?.epoch != epoch) {
      name.clear();
      description.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
      return const SizedBox.shrink();
    }
    final busy = state.phase == CategoryActionPhase.submitting;
    final fresh = source == null || action.fresh(source!);
    final latest = source == null
        ? null
        : list?.page.items.where((c) => c.id == source!.id).firstOrNull;
    if (confirming) {
      return ConfirmationDialog(
          title: widget.deleting
              ? 'Xác nhận xóa danh mục'
              : source == null
                  ? 'Xác nhận tạo danh mục'
                  : 'Xác nhận sửa danh mục',
          message:
              '${widget.deleting ? source!.name : name.text.trim()}${source == null ? '' : '\nMã danh mục: ${source!.id}'}\n${widget.deleting ? 'Xóa danh mục này? Danh mục đang được sử dụng sẽ không thể xóa.' : description.text.trim()}${fresh ? '' : '\nDữ liệu đã thay đổi. Đóng xác nhận để tải và đối chiếu lại.'}',
          confirmLabel: widget.deleting ? 'Xác nhận xóa' : 'Xác nhận lưu',
          destructive: widget.deleting,
          onConfirm: action.canSubmit(source) ? submit : null,
          onCancel: () => setState(() => confirming = false));
    }
    return PopScope(
        canPop: !busy,
        child: Dialog(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Form(
                  key: form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                          widget.deleting
                              ? 'Xóa danh mục'
                              : source == null
                                  ? 'Thêm danh mục'
                                  : 'Sửa danh mục',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: AppSpacing.md),
                      if (widget.deleting) ...[
                        Text(source!.name),
                        Text(source!.description ?? 'Chưa có mô tả')
                      ] else ...[
                        AppTextField(
                            key: const ValueKey('category-name'),
                            controller: name,
                            label: 'Tên danh mục',
                            enabled: !busy,
                            validator: categoryFieldError,
                            errorText: edited.contains('name')
                                ? null
                                : state.fields['name'],
                            onChanged: (_) =>
                                setState(() => edited.add('name'))),
                        const SizedBox(height: AppSpacing.md),
                        TextFormField(
                            key: const ValueKey('category-description'),
                            controller: description,
                            enabled: !busy,
                            minLines: 3,
                            maxLines: 6,
                            decoration: const InputDecoration(
                                labelText: 'Mô tả', errorMaxLines: 4),
                            validator: categoryFieldError,
                            forceErrorText: edited.contains('description')
                                ? null
                                : state.fields['description'],
                            onChanged: (_) =>
                                setState(() => edited.add('description'))),
                      ],
                      if (!fresh) ...[
                        const Text(
                            'Thông tin đã cũ hoặc trang đang tải. Tải lại và kiểm tra trước khi lưu/xóa.'),
                        if (latest != null) ...[
                          Text(
                              'Bản vừa tải: ${latest.name}\n${latest.description ?? 'Chưa có mô tả'}'),
                          const SizedBox(height: AppSpacing.md),
                          AppButton(
                              label: 'Dùng bản vừa tải, giữ nội dung nhập',
                              variant: AppButtonVariant.outlined,
                              onPressed: busy
                                  ? null
                                  : () => setState(() => source = latest)),
                        ],
                      ],
                      if (state.message != null)
                        Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.md),
                            child: Semantics(
                                liveRegion: true, child: Text(state.message!))),
                      if ([
                        CategoryActionPhase.unknown,
                        CategoryActionPhase.blocked
                      ].contains(state.phase)) ...[
                        AppButton(
                            label: 'Tải lại danh sách',
                            variant: AppButtonVariant.outlined,
                            onPressed: () => ref
                                .read(adminCategoriesProvider.notifier)
                                .refresh()),
                        const SizedBox(height: AppSpacing.sm),
                        AppButton(
                            label: 'Đã đối chiếu, cho phép thao tác mới',
                            variant: AppButtonVariant.outlined,
                            onPressed: action.canReconcile
                                ? () => action.acknowledge()
                                : null),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      AppButton(
                          label: widget.deleting
                              ? 'Kiểm tra và xóa'
                              : 'Kiểm tra và lưu',
                          isLoading: busy,
                          variant: widget.deleting
                              ? AppButtonVariant.destructive
                              : AppButtonVariant.primary,
                          onPressed: action.canSubmit(source)
                              ? () {
                                  if (widget.deleting ||
                                      form.currentState!.validate()) {
                                    FocusScope.of(context).unfocus();
                                    setState(() => confirming = true);
                                  }
                                }
                              : null),
                      const SizedBox(height: AppSpacing.sm),
                      AppButton(
                          label: 'Đóng',
                          variant: AppButtonVariant.text,
                          onPressed:
                              busy ? null : () => Navigator.of(context).pop()),
                    ],
                  ))),
        )));
  }
}
