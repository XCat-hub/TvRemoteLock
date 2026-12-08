import '../models/tv_models.dart';

/// 电视列表存储：保存已添加的电视条目，局域网令牌存入系统安全存储。见 6.2。
class TvListStore {
  final List<TvDeviceEntry> _devices = [];

  List<TvDeviceEntry> get devices => List.unmodifiable(_devices);

  Future<void> load() async {
    // TODO(阶段 1): 从本地存储和安全存储加载
  }

  Future<void> upsert(TvDeviceEntry entry) async {
    // TODO(阶段 1): 持久化并按 deviceId 合并
    _devices.removeWhere((d) => d.deviceId == entry.deviceId);
    _devices.add(entry);
  }

  Future<void> remove(String deviceId) async {
    _devices.removeWhere((d) => d.deviceId == deviceId);
  }
}
