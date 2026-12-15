import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class StepNotificationSwitch extends StatefulWidget {
  const StepNotificationSwitch({super.key, required this.connected});

  final bool connected;

  @override
  State<StepNotificationSwitch> createState() => _StepNotificationSwitchState();
}

class _StepNotificationSwitchState extends State<StepNotificationSwitch>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('gains_and_guide/step_notification');
  bool? _enabled;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _read();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _read();
  }

  Future<void> _read() async {
    try {
      final enabled = await _channel.invokeMethod<bool>('enabled');
      if (mounted && !_busy) setState(() => _enabled = enabled);
    } on MissingPluginException {
      // The notification is only available on Android.
    } on PlatformException {
      if (mounted) setState(() => _enabled = null);
    }
  }

  Future<void> _change(bool enable) async {
    setState(() => _busy = true);
    try {
      final enabled =
          await _channel.invokeMethod<bool>(enable ? 'enable' : 'disable');
      if (mounted) setState(() => _enabled = enabled);
    } on PlatformException catch (error) {
      if (!mounted) return;
      final denied = error.code == 'permission';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(denied
            ? '걸음 알림을 켜려면 알림과 신체 활동 권한을 허용해 주세요.'
            : '걸음 알림을 변경하지 못했어요. 다시 시도해 주세요.'),
        action: denied
            ? SnackBarAction(
                label: '설정',
                onPressed: () => _channel.invokeMethod<bool>('settings'),
              )
            : null,
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    if (enabled == null || (!widget.connected && !enabled)) {
      return const SizedBox.shrink();
    }
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: const Text('알림창에 오늘 걸음 표시'),
      value: enabled,
      onChanged: _busy ? null : _change,
    );
  }
}
