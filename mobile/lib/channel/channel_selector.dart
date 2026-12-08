import '../models/tv_models.dart';

/// 通道选择：按 docs/implementation.md 6.3 顺序选择局域网、外网或不可达。
class ChannelSelector {
  /// 1) 有局域网令牌且 1.5s 内 `/info` 校验通过 → lan
  /// 2) 已登录且已绑定到当前账号 → remote
  /// 3) 其他 → unreachable
  TvChannelKind select({
    required TvDeviceEntry device,
    required bool lanReachable,
    required bool accountSignedIn,
  }) {
    if (device.hasLanToken && lanReachable) return TvChannelKind.lan;
    if (accountSignedIn && device.boundToAccount) return TvChannelKind.remote;
    return TvChannelKind.unreachable;
  }
}
