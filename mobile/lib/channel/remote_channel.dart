import '../api/tv_api.dart';
import '../models/tv_models.dart';

/// 外网通道：经 `https://<server>/api/devices/{deviceId}/tv`，携带账号会话令牌。见 4.2、6.1。
class RemoteChannel implements TvTransport {
  RemoteChannel({
    required this.serverBaseUrl,
    required this.deviceId,
    required this.sessionToken,
  });

  final String serverBaseUrl;
  final String deviceId;
  final String sessionToken;

  @override
  TvChannelKind get kind => TvChannelKind.remote;

  @override
  Future<Map<String, dynamic>> send({
    required String method,
    required String path,
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) {
    // TODO(阶段 2): 仅使用 HTTPS 发送中继请求并处理 subscription_required / device_offline / timeout
    throw UnimplementedError('RemoteChannel.send');
  }
}
