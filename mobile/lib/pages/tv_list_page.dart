import 'package:flutter/material.dart';

import 'account_page.dart';
import 'add_tv_page.dart';

/// 电视列表页：已添加的电视、当前通道、是否锁定；入口：添加电视、账号。见 6.5。
class TvListPage extends StatelessWidget {
  const TvListPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('TvRemoteLock'),
        actions: [
          IconButton(
            tooltip: 'Account',
            icon: const Icon(Icons.person_outline),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AccountPage()),
              );
            },
          ),
        ],
      ),
      body: const Center(
        child: Text('No TVs added yet (TODO: stage 1)'),
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add TV',
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const AddTvPage()),
          );
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}
