import 'package:flutter/material.dart';

/// 历史页：最近 30 天每天的用量。见 6.5。
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.deviceId});

  final String deviceId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: Center(child: Text('TODO: 30-day history for $deviceId')),
    );
  }
}
