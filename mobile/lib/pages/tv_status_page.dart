import 'package:flutter/material.dart';

/// 状态页：今日已用、剩余、是否锁定、快捷加时、立即锁定/解除锁定、防护未生效警告。
/// 前台轮询：局域网 5s，外网 10s。见 6.5、6.6。
class TvStatusPage extends StatelessWidget {
  const TvStatusPage({super.key, required this.deviceId});

  final String deviceId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Status')),
      body: Center(child: Text('TODO: status for $deviceId')),
    );
  }
}
