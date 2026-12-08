import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/services/closet_api_client.dart';
import '../../../data/services/server_config_store.dart';
import '../theme/closet_colors.dart';
import '../theme/closet_typography.dart';
import 'tactile_button.dart';

/// Opens the bottom sheet to configure and test the LAN / Dev backend server URL.
Future<void> showServerConfigSheet(BuildContext context) {
  if (!kAllowServerUrlOverride) {
    return Future<void>.value();
  }
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => const _ServerConfigSheet(),
  );
}

class _ServerConfigSheet extends StatefulWidget {
  const _ServerConfigSheet();

  @override
  State<_ServerConfigSheet> createState() => _ServerConfigSheetState();
}

class _ServerConfigSheetState extends State<_ServerConfigSheet> {
  late final TextEditingController _controller;
  bool _isTesting = false;
  bool _isSaving = false;
  String? _validationError;
  ServerHealthResult? _healthResult;

  @override
  void initState() {
    super.initState();
    final apiClient = context.read<ClosetApiClient>();
    _controller = TextEditingController(text: apiClient.baseUrl);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    FocusScope.of(context).unfocus();
    final normalized = ServerUrlParser.normalizeUserInput(_controller.text);
    if (normalized == null) {
      setState(() {
        _validationError =
            'Nhập IP:Port hoặc URL hợp lệ (VD: 192.168.4.16:5080).';
        _healthResult = null;
      });
      return;
    }

    setState(() {
      _validationError = null;
      _healthResult = null;
      _isTesting = true;
    });

    final apiClient = context.read<ClosetApiClient>();
    final result = await apiClient.checkHealthAt(normalized);
    if (!mounted) return;
    setState(() {
      _isTesting = false;
      _healthResult = result;
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    final normalized = ServerUrlParser.normalizeUserInput(_controller.text);
    if (normalized == null) {
      setState(() {
        _validationError =
            'Nhập IP:Port hoặc URL hợp lệ (VD: 192.168.4.16:5080).';
      });
      return;
    }

    setState(() {
      _validationError = null;
      _isSaving = true;
    });

    final store = context.read<ServerConfigStore>();
    final apiClient = context.read<ClosetApiClient>();
    await store.saveBaseUrl(normalized);
    apiClient.updateBaseUrl(normalized);

    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Đã đổi địa chỉ máy chủ: $normalized')),
      );
  }

  Future<void> _resetToDefault() async {
    FocusScope.of(context).unfocus();
    final store = context.read<ServerConfigStore>();
    final apiClient = context.read<ClosetApiClient>();
    await store.clearBaseUrl();
    apiClient.resetBaseUrl();
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Đã khôi phục mặc định: ${apiClient.baseUrl}'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.closetColors;
    final textTheme = Theme.of(context).textTheme;
    final apiClient = context.read<ClosetApiClient>();
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.hairlineSand,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(
                'Cấu hình máy chủ (LAN / Dev)',
                style: textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Mặc định kết nối máy chủ Render live (lượt đầu có thể mất 30–50 giây để thức dậy). Khi chạy thử máy chủ cục bộ cùng Wi-Fi, bạn có thể nhập IPv4 (VD: 192.168.4.16:5080).',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('server_url_field'),
              controller: _controller,
              keyboardType: TextInputType.url,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_validationError != null || _healthResult != null) {
                  setState(() {
                    _validationError = null;
                    _healthResult = null;
                  });
                }
              },
              decoration: InputDecoration(
                labelText: 'Địa chỉ máy chủ',
                hintText: 'https://closetmind-jkn9.onrender.com',
                errorText: _validationError,
                prefixIcon: Icon(
                  Icons.dns_outlined,
                  color: colors.warmUmber,
                ),
                suffixIcon: IconButton(
                  tooltip: 'Xóa địa chỉ',
                  onPressed: () {
                    _controller.clear();
                    setState(() {
                      _validationError = null;
                      _healthResult = null;
                    });
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Mặc định lúc build: ${apiClient.defaultBaseUrl}',
              style: ClosetTypography.tabular(textTheme.bodySmall),
            ),
            if (_healthResult != null) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _healthResult!.ok
                        ? colors.sageMist
                        : colors.crimsonContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _healthResult!.ok
                            ? Icons.check_circle_outline_rounded
                            : Icons.error_outline_rounded,
                        size: 18,
                        color: _healthResult!.ok
                            ? colors.deepSage
                            : colors.crimson,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _healthResult!.ok
                              ? 'Kết nối thành công (${_healthResult!.elapsedMs} ms).'
                              : (_healthResult!.errorMessage ??
                                    'Không thể kết nối tới máy chủ.'),
                          style: ClosetTypography.tabular(
                            textTheme.bodySmall?.copyWith(
                              color: _healthResult!.ok
                                  ? colors.deepSage
                                  : colors.crimson,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TactileButton(
                    key: const Key('server_test_button'),
                    label: 'Kiểm tra',
                    icon: const Icon(Icons.wifi_tethering_rounded),
                    variant: ClosetButtonVariant.secondary,
                    isLoading: _isTesting,
                    expanded: true,
                    onPressed: (_isTesting || _isSaving)
                        ? null
                        : _testConnection,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TactileButton(
                    key: const Key('server_save_button'),
                    label: 'Lưu & áp dụng',
                    icon: const Icon(Icons.check_rounded),
                    variant: ClosetButtonVariant.primary,
                    isLoading: _isSaving,
                    expanded: true,
                    onPressed: (_isTesting || _isSaving) ? null : _save,
                  ),
                ),
              ],
            ),
            if (apiClient.hasCustomBaseUrl) ...[
              const SizedBox(height: 10),
              TactileButton(
                key: const Key('server_reset_button'),
                label: 'Khôi phục mặc định',
                variant: ClosetButtonVariant.secondary,
                expanded: true,
                onPressed: (_isTesting || _isSaving) ? null : _resetToDefault,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
