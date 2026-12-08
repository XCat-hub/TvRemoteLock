import 'package:flutter/material.dart';

/// 规则页：总开关、周一到周日限额（支持工作日/周末统一设置）。见 6.5。
class RulesPage extends StatelessWidget {
  const RulesPage({super.key, required this.deviceId});

  final String deviceId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rules')),
      body: Center(child: Text('TODO: rules for $deviceId')),
    );
  }
}
