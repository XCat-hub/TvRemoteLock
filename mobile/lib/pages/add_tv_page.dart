import 'package:flutter/material.dart';

/// 添加电视页：发现到的局域网电视、手动输入地址和端口、输入绑定码。见 6.4、6.5。
class AddTvPage extends StatelessWidget {
  const AddTvPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add TV')),
      body: const Center(
        child: Text('TODO: LAN discovery / manual address / bind code'),
      ),
    );
  }
}
