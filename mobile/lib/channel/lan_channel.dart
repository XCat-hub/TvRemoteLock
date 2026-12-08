import '../api/tv_api.dart';
import '../models/tv_models.dart';

/// 局域网通道：直连 `http://<host>:<port>/api/tv`，携带局域网令牌。见 4.2、6.1。
class LanChannel implements TvTransport {
  LanChannel({
    required this.host,
    required this.port,
    this.token,
  });

  final String host;
  final int port;
  final String? token;

  @override
  TvChannelKind get kind => TvChannelKind.lan;

  @override
  Future<Map<String, dynamic>> send({
    required String method,
    required String path,
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) {
    // TODO(阶段 1): 发送明文 HTTP 请求并处理 4.6 错误码
    throw UnimplementedError('LanChannel.send');
  }
}
