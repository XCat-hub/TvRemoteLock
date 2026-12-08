import 'package:flutter/material.dart';

/// 账号页：注册、登录、退出、删除账号；订阅状态与到期时间；打开浏览器进入服务端订阅页。
/// 不包含支付代码，也不显示价格。见 6.1、6.4、6.5。
class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: const Center(
        child: Text('TODO: sign in / subscription status / open web subscribe'),
      ),
    );
  }
}
