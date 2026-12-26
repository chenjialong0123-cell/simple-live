import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:simple_live_app/app/log.dart';

/// 斗鱼扫码登录状态
enum DouyuQRState {
  /// 客户端还未扫码
  waiting,

  /// 已扫码，等待手机端确认
  scanned,

  /// 确认成功
  success,

  /// 二维码失效/取消
  expired,

  /// 手机端拒绝授权
  rejected,

  /// 其他异常
  failed,
}

/// 扫码登录会话
class DouyuQRLoginSession {
  final String code;
  final String qrUrl;
  final int expire;
  DouyuQRLoginSession({
    required this.code,
    required this.qrUrl,
    required this.expire,
  });
}

/// 轮询结果
class DouyuQRPollResult {
  final DouyuQRState state;
  final String msg;
  final String? cookie;
  final String? nickname;
  final String? userId;
  final String? ltp0;
  DouyuQRPollResult({
    required this.state,
    this.msg = "",
    this.cookie,
    this.nickname,
    this.userId,
    this.ltp0,
  });
}

/// 斗鱼扫码登录协议实现。
/// 参考斗鱼官方登录页（passport.douyu.com/index/login）实测协议：
/// 1. POST /scan/generateCode  -> {error:0, data:{expire, url, code}}
/// 2. GET  /japi/scan/auth     -> error: -2未扫码 / 1已扫码待确认 / 0成功(data.url) / -1失效
/// 3. GET data.url 多跳（JSONP），登录 cookie 由 Set-Cookie 下发
class DouyuLoginService {
  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';
  static const String _referer = 'https://passport.douyu.com/index/login';

  /// 登录相关请求专用 client：不自动跟随重定向，手动逐跳以保留中间跳 Set-Cookie
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      followRedirects: false,
      validateStatus: (_) => true,
      responseType: ResponseType.plain,
    ),
  );

  static Map<String, String> get _baseHeaders => {
        'User-Agent': _ua,
        'Referer': _referer,
      };

  /// 生成登录二维码
  static Future<DouyuQRLoginSession> generateQRCode() async {
    final resp = await _dio.post(
      'https://passport.douyu.com/scan/generateCode',
      data: 'client_id=1&isMultiAccount=0',
      options: Options(
        headers: {
          ..._baseHeaders,
          'Origin': 'https://passport.douyu.com',
          'X-Requested-With': 'XMLHttpRequest',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
      ),
    );
    final body = resp.data.toString();
    final dynamic json = _tryDecode(body);
    if (json is! Map || json['error'] == null) {
      throw Exception("斗鱼二维码接口响应异常（可能被风控或接口已变更）");
    }
    if (json['error'] != 0) {
      throw Exception("斗鱼返回错误：${json['data']}");
    }
    final data = json['data'];
    final code = data['code']?.toString() ?? "";
    final url = data['url']?.toString() ?? "";
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(code) || url.isEmpty) {
      throw Exception("斗鱼二维码响应不完整");
    }
    return DouyuQRLoginSession(
      code: code,
      qrUrl: url,
      expire: int.tryParse(data['expire']?.toString() ?? "300") ?? 300,
    );
  }

  /// 轮询一次扫码状态；确认成功时自动完成 cookie 换取
  static Future<DouyuQRPollResult> pollQRCode(String code) async {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(code)) {
      return DouyuQRPollResult(state: DouyuQRState.failed, msg: "非法的二维码 code");
    }
    final resp = await _dio.get(
      'https://passport.douyu.com/japi/scan/auth',
      queryParameters: {
        'time': DateTime.now().millisecondsSinceEpoch.toString(),
        'code': code,
      },
      options: Options(
        headers: {
          ..._baseHeaders,
          'X-Requested-With': 'XMLHttpRequest',
        },
      ),
    );
    final body = resp.data.toString();
    final dynamic json = _tryDecode(body);
    if (json is! Map || json['error'] == null) {
      throw Exception("斗鱼扫码状态响应异常（可能被风控或接口已变更）");
    }
    final msg = json['msg']?.toString() ?? "";
    final ltp0FromPoll = _findCookie(resp.headers, 'LTP0');
    switch (json['error']) {
      case 0:
        final exchangeUrl = json['data']?['url']?.toString();
        if (exchangeUrl == null || exchangeUrl.isEmpty) {
          throw Exception("登录确认成功但响应缺少回调 URL");
        }
        final exchanged = await _exchangeLoginCookie(exchangeUrl);
        if (exchanged.cookie.isEmpty) {
          throw Exception("登录确认成功但未获得 Cookie，接口可能已变更");
        }
        var nickname = exchanged.acfNickname;
        var userId = exchanged.acfUid;
        final ltp0 = ltp0FromPoll ?? exchanged.ltp0;
        return DouyuQRPollResult(
          state: DouyuQRState.success,
          cookie: exchanged.cookie,
          nickname: nickname.isEmpty ? null : Uri.decodeComponent(nickname),
          userId: userId.isEmpty ? null : userId,
          ltp0: ltp0,
        );
      case 1:
        return DouyuQRPollResult(state: DouyuQRState.scanned, msg: msg);
      case -2:
        return DouyuQRPollResult(state: DouyuQRState.waiting, msg: msg);
      case -1:
        return DouyuQRPollResult(state: DouyuQRState.expired, msg: msg);
      default:
        return DouyuQRPollResult(state: DouyuQRState.rejected, msg: msg);
    }
  }

  /// 请求登录回调 URL（JSONP），逐跳累积 Set-Cookie。
  /// 斗鱼可能在 302 跳转链中间跳下发登录 cookie，自动跟随重定向只能读到最后一跳，
  /// 因此这里手动逐跳请求并累积所有 Set-Cookie。
  static Future<_ExchangeResult> _exchangeLoginCookie(String rawUrl) async {
    // 入口 URL 也可能是不带 scheme 的相对地址，统一以 passport 域为基准解析
    var cur = rawUrl.startsWith('http')
        ? rawUrl
        : Uri.parse('https://passport.douyu.com/').resolve(rawUrl).toString();
    _checkDouyuUrl(cur);
    final seen = <String, String>{};
    var converged = false;
    for (var hop = 0; hop < 8; hop++) {
      Log.d("斗鱼登录跳转 [$hop]: $cur");
      final resp = await _dio.get(cur, options: Options(headers: _baseHeaders));
      // 收集本跳 Set-Cookie（空值表示清除，跳过）
      for (final c in _parseSetCookies(resp.headers)) {
        if (c.value.isNotEmpty) {
          seen[c.name] = c.value;
        }
      }
      final status = resp.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final loc = resp.headers['location']?.first;
        if (loc == null) {
          throw Exception("斗鱼登录回调返回 $status 但无跳转地址，登录链中断");
        }
        // Location 可能是相对路径（如 /api/passport/login?...）或协议相对（//host/path），
        // 需要基于当前 URL 解析成绝对地址后再校验域名。
        final next = Uri.parse(cur).resolve(loc).toString();
        _checkDouyuUrl(next);
        cur = next;
        continue;
      }
      if (status >= 400) {
        throw Exception("斗鱼登录回调终点返回 HTTP $status（风控或接口变更）");
      }
      converged = true;
      break;
    }
    if (!converged) {
      throw Exception("斗鱼登录回调连续 8 跳未到终点，接口可能已变更");
    }
    final cookieStr =
        seen.entries.map((e) => '${e.key}=${e.value}').join('; ');
    return _ExchangeResult(
      cookie: cookieStr,
      acfUid: seen['acf_uid'] ?? "",
      acfNickname: seen['acf_nickname'] ?? "",
      ltp0: seen['LTP0'] ?? "",
    );
  }

  /// 仅允许斗鱼官方域名（防 SSRF）。
  /// 注意：斗鱼登录回调链里会下发 http:// 的中间跳，因此协议上放开 http/https，
  /// 真正防止被诱导请求任意地址的是域名白名单。
  static void _checkDouyuUrl(String rawUrl) {
    final u = Uri.parse(rawUrl);
    if (u.scheme != 'https' && u.scheme != 'http') {
      throw Exception("拒绝非 HTTP(S) 回调：scheme='${u.scheme}' url=$rawUrl");
    }
    if (u.host != 'douyu.com' && !u.host.endsWith('.douyu.com')) {
      throw Exception("拒绝非斗鱼域名回调：host='${u.host}' url=$rawUrl");
    }
  }

  /// 用 LTP0 长期凭证续期主站 cookie（acf_* 约 6 天过期）。
  /// 协议：GET passport.douyu.com/lapi/passport/iframe/safeAuth（Cookie: LTP0=..）
  ///      -> 302 到 www.douyu.com/api/passport/login?...&loginType=safeAuth
  ///      -> 跟随该 URL 下发新的 acf_* 全套 cookie
  /// 返回新的 cookie 串，失败返回 null。
  static Future<String?> renewCookie(String ltp0) async {
    if (ltp0.isEmpty) return null;
    try {
      final resp = await _dio.get(
        'https://passport.douyu.com/lapi/passport/iframe/safeAuth',
        queryParameters: {
          'client_id': '1',
          'time': DateTime.now().millisecondsSinceEpoch.toString(),
        },
        options: Options(
          headers: {
            ..._baseHeaders,
            'Cookie': 'LTP0=$ltp0',
            'X-Requested-With': 'XMLHttpRequest',
          },
        ),
      );
      final loc = resp.headers['location']?.first;
      if (loc == null) {
        Log.d("斗鱼续期：safeAuth 未返回跳转");
        return null;
      }
      final exchanged = await _exchangeLoginCookie(Uri.parse(loc).toString());
      if (exchanged.cookie.isEmpty) return null;
      return exchanged.cookie;
    } catch (e) {
      Log.logPrint(e);
      return null;
    }
  }

  /// 校验 cookie 是否为有效登录态（探针：关注列表接口）
  static Future<bool> verifyCookie(String cookie) async {
    try {
      final resp = await _dio.get(
        'https://www.douyu.com/wgapi/livenc/liveweb/follow/top3',
        options: Options(
          headers: {
            ..._baseHeaders,
            'Cookie': cookie,
            'Referer': 'https://www.douyu.com/',
          },
        ),
      );
      final dynamic json = _tryDecode(resp.data.toString());
      return json is Map && json['error'] == 0;
    } catch (e) {
      return false;
    }
  }

  static dynamic _tryDecode(String s) {
    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      return json.decode(s.substring(start, end + 1));
    } catch (_) {
      return null;
    }
  }

  static List<_Cookie> _parseSetCookies(Headers headers) {
    final result = <_Cookie>[];
    for (final raw in headers['set-cookie'] ?? const <String>[]) {
      final first = raw.split(';')[0];
      final idx = first.indexOf('=');
      if (idx <= 0) continue;
      result.add(_Cookie(
        first.substring(0, idx).trim(),
        first.substring(idx + 1).trim(),
      ));
    }
    return result;
  }

  static String? _findCookie(Headers headers, String name) {
    for (final c in _parseSetCookies(headers)) {
      if (c.name == name && c.value.isNotEmpty) return c.value;
    }
    return null;
  }
}

class _Cookie {
  final String name;
  final String value;
  _Cookie(this.name, this.value);
}

class _ExchangeResult {
  final String cookie;
  final String acfUid;
  final String acfNickname;
  final String ltp0;
  _ExchangeResult({
    required this.cookie,
    required this.acfUid,
    required this.acfNickname,
    required this.ltp0,
  });
}
