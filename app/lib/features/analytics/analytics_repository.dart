import 'package:app_starter/core/network/api_client.dart';

/// App 侧只负责上报；汇总在官网 `/admin` 查看。
class AnalyticsRepository {
  AnalyticsRepository({ApiClient? apiClient}) : _api = apiClient ?? ApiClient();

  final ApiClient _api;

  /// 日活心跳（服务端同日去重）。失败静默。
  Future<void> ping() async {
    try {
      await _api.post('/api/analytics/ping', authed: true);
    } catch (_) {}
  }

  Future<void> track(String name, {Map<String, dynamic>? props}) async {
    try {
      await _api.post(
        '/api/analytics/event',
        body: {
          'name': name,
          'props': ?props,
        },
        authed: true,
      );
    } catch (_) {}
  }
}
