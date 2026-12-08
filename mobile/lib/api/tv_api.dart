import '../models/tv_models.dart';

/// 抽象传输通道：局域网通道和外网通道实现同一套请求发送接口。
abstract class TvTransport {
  TvChannelKind get kind;

  Future<Map<String, dynamic>> send({
    required String method,
    required String path,
    Map<String, String>? query,
    Map<String, dynamic>? body,
  });
}

/// 电视接口层：封装 docs/implementation.md 4.4 全部接口，对上层隐藏通道差异。
class TvApiClient {
  TvApiClient(this.transport);

  final TvTransport transport;

  Future<TvInfo> getInfo() => throw UnimplementedError('GET /info');
  Future<String> loginWithPin(String pin) =>
      throw UnimplementedError('POST /auth/login');
  Future<void> changePin(String oldPin, String newPin) =>
      throw UnimplementedError('POST /auth/pin');
  Future<TvStatus> getStatus() => throw UnimplementedError('GET /status');
  Future<TvRules> getRules() => throw UnimplementedError('GET /rules');
  Future<TvStatus> putRules(TvRules rules) =>
      throw UnimplementedError('PUT /rules');
  Future<TvStatus> addBonus(int minutes) =>
      throw UnimplementedError('POST /bonus');
  Future<TvStatus> lock() => throw UnimplementedError('POST /lock');
  Future<TvStatus> unlock() => throw UnimplementedError('POST /unlock');
  Future<List<HistoryEntry>> getHistory({int days = 30}) =>
      throw UnimplementedError('GET /history');
}
