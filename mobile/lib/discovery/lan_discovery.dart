/// 发现到的局域网电视。
class DiscoveredTv {
  const DiscoveredTv({
    required this.deviceId,
    required this.deviceName,
    required this.host,
    required this.port,
    required this.protocolVersion,
  });

  final String deviceId;
  final String deviceName;
  final String host;
  final int port;
  final int protocolVersion;
}

/// 局域网发现：浏览 `_tvremotelock._tcp`，见 docs/implementation.md 4.3、6.1。
class LanDiscovery {
  static const serviceType = '_tvremotelock._tcp';

  Stream<List<DiscoveredTv>> scan() {
    // TODO(阶段 1): 选定 mDNS 插件后实现服务浏览
    return const Stream.empty();
  }
}
