import 'package:flutter/material.dart';

/// PIN 登录页：局域网添加电视或令牌失效时输入 PIN 换取令牌。见 6.4、6.5、6.7。
class PinLoginPage extends StatelessWidget {
  const PinLoginPage({super.key, required this.deviceName});

  final String deviceName;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(deviceName)),
      body: const Center(child: Text('TODO: PIN login')),
    );
  }
}
