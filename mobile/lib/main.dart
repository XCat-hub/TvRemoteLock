import 'package:flutter/material.dart';

import 'pages/tv_list_page.dart';

void main() {
  runApp(const TvRemoteLockApp());
}

class TvRemoteLockApp extends StatelessWidget {
  const TvRemoteLockApp({super.key});

  @override
  Widget build(BuildContext context) {
    // TODO(阶段 1): 接入本地化资源（默认英文 + 简体中文，见 docs/implementation.md 6.5）
    return MaterialApp(
      title: 'TvRemoteLock',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const TvListPage(),
    );
  }
}
