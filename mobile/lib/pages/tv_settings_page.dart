import 'package:flutter/material.dart';

/// 电视设置页：修改 PIN（仅局域网）、解绑、从列表移除。见 6.5。
class TvSettingsPage extends StatelessWidget {
  const TvSettingsPage({super.key, required this.deviceId});

  final String deviceId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('TV Settings')),
      body: Center(child: Text('TODO: settings for $deviceId')),
    );
  }
}
