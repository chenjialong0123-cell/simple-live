import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/sync_service.dart';
import 'package:uuid/uuid.dart';

/// 斗鱼账号设备间扫码登录的二维码载荷。
///
/// 两个方向共用一个协议：[type] 区分谁出码：
/// - [offer]：已登录设备 A 出码，B 扫码后从 A 拉取登录态（或直接用内嵌 payload）
/// - [request]：未登录设备 B 出码，A 扫码后把登录态推送到 B 的回调地址
///
/// 二维码内容为一段 JSON（前缀 slacc: 便于识别）。
class DouyuAccountQRPayload {
  static const String prefix = 'slacc:';

  /// offer / request
  final String type;

  /// 一次性令牌，防止二维码被重复/重放使用
  final String token;

  /// 出码方名称
  final String deviceName;

  /// 局域网 HTTP 地址（仅 offer 方向：http://ip:port）
  final String? lanUrl;

  /// 所有候选局域网地址（多网卡时逐个尝试）
  final List<String> lanList;

  /// 请求方回调地址（仅 request 方向：A 扫码后 POST 到这里）
  final String? callbackUrl;

  /// 所有候选回调地址（多网卡时逐个尝试）
  final List<String> callbackList;

  /// 内嵌登录态（回退用：不在同一局域网时直接编码进二维码）
  final Map<String, dynamic>? embedded;

  /// 生成时间戳
  final int ts;

  DouyuAccountQRPayload({
    required this.type,
    required this.token,
    required this.deviceName,
    this.lanUrl,
    this.lanList = const [],
    this.callbackUrl,
    this.callbackList = const [],
    this.embedded,
    required this.ts,
  });

  Map<String, dynamic> toJson() => {
        'type': type,
        'token': token,
        'device': deviceName,
        if (lanUrl != null) 'lan': lanUrl,
        if (lanList.isNotEmpty) 'lans': lanList,
        if (callbackUrl != null) 'cb': callbackUrl,
        if (callbackList.isNotEmpty) 'cbs': callbackList,
        if (embedded != null) 'data': embedded,
        'ts': ts,
      };

  static DouyuAccountQRPayload? fromJson(Map<String, dynamic> json) {
    try {
      return DouyuAccountQRPayload(
        type: json['type']?.toString() ?? '',
        token: json['token']?.toString() ?? '',
        deviceName: json['device']?.toString() ?? '',
        lanUrl: json['lan']?.toString(),
        lanList: json['lans'] is List
            ? (json['lans'] as List).map((e) => e.toString()).toList()
            : const [],
        callbackUrl: json['cb']?.toString(),
        callbackList: json['cbs'] is List
            ? (json['cbs'] as List).map((e) => e.toString()).toList()
            : const [],
        embedded: json['data'] is Map
            ? Map<String, dynamic>.from(json['data'] as Map)
            : null,
        ts: int.tryParse(json['ts']?.toString() ?? '0') ?? 0,
      );
    } catch (e) {
      return null;
    }
  }

  /// 编码成二维码字符串
  String encode() => prefix + json.encode(toJson());

  /// 解析二维码字符串（非本协议的码返回 null）
  static DouyuAccountQRPayload? decode(String raw) {
    if (!raw.startsWith(prefix)) return null;
    try {
      final map = json.decode(raw.substring(prefix.length));
      if (map is! Map) return null;
      return fromJson(Map<String, dynamic>.from(map));
    } catch (e) {
      return null;
    }
  }

  /// 二维码有效期 5 分钟
  bool get isExpired =>
      DateTime.now().millisecondsSinceEpoch - ts > 5 * 60 * 1000;
}

/// 斗鱼账号设备间扫码登录服务
class DouyuAccountTransferService extends GetxService {
  static DouyuAccountTransferService get instance =>
      Get.find<DouyuAccountTransferService>();

  final _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 8),
  ));

  /// 已使用的令牌，防重放
  final Set<String> _usedTokens = {};

  /// 当前等待扫码授权的请求（request 方向：B 出码后等待 A 推送）
  String? _pendingRequestToken;

  /// 局域网服务的 HTTP 端口（与 SyncService 一致）
  static int get httpPort => SyncService.httpPort;

  String _newToken() => const Uuid().v4().replaceAll('-', '');

  /// 构造当前登录态载荷
  Map<String, dynamic>? _buildLoginData() {
    final svc = DouyuAccountService.instance;
    if (!svc.hasCookie.value) return null;
    return {
      'cookie': svc.cookie,
      'ltp0': svc.ltp0,
      'nickname': svc.nickname.value,
    };
  }

  /// 应用登录态（扫码方收到数据后调用）
  bool _applyLoginData(Map<String, dynamic>? data) {
    if (data == null) return false;
    final cookie = data['cookie']?.toString() ?? '';
    if (cookie.isEmpty) return false;
    DouyuAccountService.instance.setLoginResult(
      cookie: cookie,
      nickname: data['nickname']?.toString(),
      ltp0: data['ltp0']?.toString(),
    );
    return true;
  }

  /// ---------- 方向一：已登录设备 A 出码（offer） ----------

  /// 生成 offer 二维码内容。
  /// [includeEmbedded] 为 true 时把登录态直接内嵌（不同局域网也能用）。
  Future<String> buildOfferQr({required bool includeEmbedded}) async {
    final token = _newToken();
    final name = await SyncService.instance.getDeviceName();
    final ips = await SyncService.instance.getLanIpCandidates();
    final lanUrl = ips.isNotEmpty ? 'http://${ips.first}:$httpPort' : '';

    final payload = DouyuAccountQRPayload(
      type: 'offer',
      token: token,
      deviceName: name,
      lanUrl: lanUrl.isNotEmpty ? lanUrl : null,
      lanList: ips.map((ip) => 'http://$ip:$httpPort').toList(),
      // 内嵌模式：直接把登录态编码进二维码，扫码方无需联网
      embedded: includeEmbedded ? _buildLoginData() : null,
      ts: DateTime.now().millisecondsSinceEpoch,
    );

    // 局域网模式：把本次登录态暂存到 HTTP 服务，等待扫码方凭 token 拉取
    if (!includeEmbedded) {
      SyncService.instance.registerAccountOffer(token, _buildLoginData());
    }
    return payload.encode();
  }

  /// 扫码方处理 offer 二维码：优先局域网拉取，失败则用内嵌数据
  Future<bool> acceptOffer(DouyuAccountQRPayload payload) async {
    if (payload.isExpired) {
      Log.d('扫码失败：二维码已过期');
      return false;
    }
    if (_usedTokens.contains(payload.token)) {
      Log.d('扫码失败：二维码已被使用');
      return false;
    }

    Map<String, dynamic>? data = payload.embedded;
    // 局域网优先：把 lan / lans 里所有候选地址逐个尝试（多网卡时尤有必要）
    final urls = <String>{
      if (payload.lanUrl != null) payload.lanUrl!,
      ...payload.lanList,
    }.toList();
    if (data == null && urls.isNotEmpty) {
      for (final base in urls) {
        try {
          final resp = await _dio.get(
            '$base/sync/account/douyu/offer',
            queryParameters: {'token': payload.token},
          );
          final json = resp.data is String
              ? jsonDecode(resp.data as String)
              : resp.data;
          if (json is Map && json['status'] == true) {
            data = json['data'] is Map
                ? Map<String, dynamic>.from(json['data'] as Map)
                : null;
            if (data != null) break;
          }
        } catch (e) {
          Log.d('局域网拉取失败 $base：${e.toString()}');
        }
      }
    }

    if (!_applyLoginData(data)) {
      Log.d('扫码失败：未获取到有效登录态');
      return false;
    }
    _usedTokens.add(payload.token);
    return true;
  }

  /// ---------- 方向二：未登录设备 B 出码（request） ----------

  /// 生成 request 二维码内容，内含 B 的回调地址，等待 A 扫码推送。
  Future<String> buildRequestQr() async {
    final token = _newToken();
    _pendingRequestToken = token;
    final name = await SyncService.instance.getDeviceName();
    final ips = await SyncService.instance.getLanIpCandidates();
    final callbacks = ips.map((ip) => 'http://$ip:$httpPort').toList();

    return DouyuAccountQRPayload(
      type: 'request',
      token: token,
      deviceName: name,
      callbackUrl: callbacks.isNotEmpty ? callbacks.first : null,
      callbackList: callbacks,
      ts: DateTime.now().millisecondsSinceEpoch,
    ).encode();
  }

  /// A 已登录设备扫描 request 二维码后，把登录态推送给 B。
  Future<bool> authorizeRequest(DouyuAccountQRPayload payload) async {
    if (payload.type != 'request') return false;
    if (payload.isExpired) {
      Log.d('授权失败：二维码已过期');
      return false;
    }
    final data = _buildLoginData();
    if (data == null) {
      Log.d('授权失败：本设备未登录斗鱼');
      return false;
    }
    final callbacks = <String>{
      if (payload.callbackUrl != null) payload.callbackUrl!,
      ...payload.callbackList,
    }.toList();
    if (callbacks.isEmpty) {
      Log.d('授权失败：二维码缺少回调地址（需两台设备在同一局域网）');
      return false;
    }

    for (final base in callbacks) {
      try {
        final resp = await _dio.post(
          '$base/sync/account/douyu/push',
          data: jsonEncode({
            'token': payload.token,
            'data': data,
          }),
          options: Options(headers: {'Content-Type': 'application/json'}),
        );
        final json = resp.data is String
            ? jsonDecode(resp.data as String)
            : resp.data;
        if (json is Map && json['status'] == true) {
          _usedTokens.add(payload.token);
          Log.d('推送登录态成功：$base');
          return true;
        }
      } catch (e) {
        Log.d('推送登录态失败 $base：${e.toString()}');
      }
    }
    return false;
  }

  /// 生成「内嵌登录态」的备用二维码（不依赖网络）。
  /// 用于 request 方向推送失败时，让对方扫这个码直接拿到登录态。
  Future<String> buildEmbeddedFallbackQr() async {
    final name = await SyncService.instance.getDeviceName();
    return DouyuAccountQRPayload(
      type: 'offer',
      token: _newToken(),
      deviceName: name,
      embedded: _buildLoginData(),
      ts: DateTime.now().millisecondsSinceEpoch,
    ).encode();
  }

  /// 供 SyncService 的 push 接口调用：接收 B 端推送来的登录态
  bool receivePush(String token, Map<String, dynamic>? data) {
    if (token.isEmpty || _pendingRequestToken != token) {
      Log.d('忽略登录态推送：令牌不匹配');
      return false;
    }
    if (!_applyLoginData(data)) return false;
    _pendingRequestToken = null;
    return true;
  }
}
