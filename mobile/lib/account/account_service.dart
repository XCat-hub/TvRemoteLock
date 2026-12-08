/// 账号与订阅状态模块（仅访问服务端，不含支付代码、不显示价格）。见 docs/implementation.md 6.1、6.4。
class AccountProfile {
  const AccountProfile({
    required this.email,
    required this.subscriptionActive,
    this.currentPeriodEnd,
    this.cancelScheduled = false,
  });

  final String email;
  final bool subscriptionActive;
  final DateTime? currentPeriodEnd;
  final bool cancelScheduled;
}

class AccountService {
  Future<void> register(String email, String password) =>
      throw UnimplementedError('POST /api/account/register');

  Future<void> login(String email, String password) =>
      throw UnimplementedError('POST /api/account/login');

  Future<void> logout() =>
      throw UnimplementedError('POST /api/account/logout');

  Future<AccountProfile> getMe() =>
      throw UnimplementedError('GET /api/account/me');

  Future<void> deleteAccount() =>
      throw UnimplementedError('DELETE /api/account');

  /// 申请一次性订阅页链接并用系统浏览器打开，见 6.4。
  Future<Uri> createSubscribeTicketUrl() =>
      throw UnimplementedError('POST /api/account/web-ticket');
}
