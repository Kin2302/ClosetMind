import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/closet_colors.dart';
import '../../../core/widgets/tactile_button.dart';
import '../view_models/auth_view_model.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _isRegisterMode = false;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitEmail(AuthViewModel vm) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();

    if (_isRegisterMode) {
      await vm.registerWithEmail(
        email: _emailController.text,
        password: _passwordController.text,
        displayName: _nameController.text,
      );
    } else {
      await vm.signInWithEmail(
        email: _emailController.text,
        password: _passwordController.text,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final vm = context.watch<AuthViewModel>();

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: colors.terracotta,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'ClosetMind',
                        style: textTheme.headlineMedium?.copyWith(
                          letterSpacing: -0.3,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Semantics(
                    header: true,
                    child: Text(
                      'Tủ đồ gọn gàng,\nphối đồ chuẩn gu mỗi sáng.',
                      style: textTheme.displaySmall,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Quản lý tủ đồ cá nhân, nhận gợi ý phối đồ theo thời tiết và lưu lại lịch mặc hằng ngày.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.warmUmber,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colors.canvas,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: colors.hairlineSand),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (vm.errorMessage != null) ...[
                          Semantics(
                            container: true,
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.crimsonContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.error_outline_rounded,
                                    size: 18,
                                    color: colors.crimson,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      vm.errorMessage!,
                                      style: textTheme.bodySmall?.copyWith(
                                        color: colors.crimson,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        TactileButton(
                          label: 'Tiếp tục với Google',
                          icon: const Icon(Icons.g_mobiledata_rounded, size: 22),
                          expanded: true,
                          isLoading: vm.isBusy,
                          onPressed: vm.isBusy ? null : vm.signInWithGoogle,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: Divider(color: colors.hairlineSand),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Text(
                                'hoặc dùng email',
                                style: textTheme.bodySmall,
                              ),
                            ),
                            Expanded(
                              child: Divider(color: colors.hairlineSand),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_isRegisterMode) ...[
                                TextFormField(
                                  controller: _nameController,
                                  textInputAction: TextInputAction.next,
                                  decoration: const InputDecoration(
                                    labelText: 'Tên hiển thị',
                                    hintText: 'Tên hiển thị của bạn',
                                    prefixIcon: Icon(
                                      Icons.person_outline_rounded,
                                    ),
                                  ),
                                  validator: (value) {
                                    if (!_isRegisterMode) return null;
                                    if (value == null || value.trim().isEmpty) {
                                      return 'Vui lòng nhập tên hiển thị.';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 12),
                              ],
                              TextFormField(
                                key: const Key('login_email_field'),
                                controller: _emailController,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Email',
                                  hintText: 'ban@example.com',
                                  prefixIcon: Icon(Icons.mail_outline_rounded),
                                ),
                                validator: (value) {
                                  final text = value?.trim() ?? '';
                                  if (text.isEmpty || !text.contains('@')) {
                                    return 'Vui lòng nhập địa chỉ email hợp lệ.';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const Key('login_password_field'),
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _submitEmail(vm),
                                decoration: InputDecoration(
                                  labelText: 'Mật khẩu',
                                  hintText: 'Tối thiểu 6 ký tự',
                                  prefixIcon: const Icon(
                                    Icons.lock_outline_rounded,
                                  ),
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword
                                        ? 'Hiện mật khẩu'
                                        : 'Ẩn mật khẩu',
                                    onPressed: () {
                                      setState(
                                        () => _obscurePassword =
                                            !_obscurePassword,
                                      );
                                    },
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                                validator: (value) {
                                  if (value == null || value.length < 6) {
                                    return 'Mật khẩu cần tối thiểu 6 ký tự.';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 16),
                              TactileButton(
                                key: const Key('login_email_submit'),
                                label: _isRegisterMode
                                    ? 'Tạo tài khoản'
                                    : 'Đăng nhập bằng email',
                                variant: ClosetButtonVariant.secondary,
                                expanded: true,
                                isLoading: vm.isBusy,
                                onPressed: vm.isBusy
                                    ? null
                                    : () => _submitEmail(vm),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Center(
                          child: TextButton(
                            onPressed: vm.isBusy
                                ? null
                                : () {
                                    vm.clearError();
                                    setState(
                                      () => _isRegisterMode = !_isRegisterMode,
                                    );
                                  },
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: colors.deepTerracottaInk,
                            ),
                            child: Text(
                              _isRegisterMode
                                  ? 'Đã có tài khoản? Đăng nhập'
                                  : 'Chưa có tài khoản? Đăng ký nhanh',
                              style: textTheme.labelMedium?.copyWith(
                                color: colors.deepTerracottaInk,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
