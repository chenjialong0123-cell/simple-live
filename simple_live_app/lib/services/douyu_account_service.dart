import 'dart:async';

import 'package:get/get.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/services/douyu_login_service.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

/// 斗鱼账号 Cookie 服务。
/// 登录后高码率流（蓝光/原画）可拿到 expire=0 永不过期地址。
class DouyuAccountService extends GetxService {
  static DouyuAccountService get instance => Get.find<DouyuAccountService>();

  var cookie = "";
  var hasCookie = false.obs;
  var nickname = "".obs;

  /// passport 域长期凭证（数月有效），用于自动续期主站 acf_* cookie
  String _ltp0 = "";
  String get ltp0 => _ltp0;
  DateTime? _lastRenewAt;
  Timer? _renewTimer;

  /// 主站 cookie 约 6 天有效，每 3 天续期一次留足缓冲
  static const Duration _renewInterval = Duration(days: 3);

  @override
  void onInit() {
    cookie = LocalStorageService.instance
        .getValue(LocalStorageService.kDouyuCookie, "");
    _ltp0 =
        LocalStorageService.instance.getValue(kDouyuLtp0Key, "") as String? ??
            "";
    nickname.value =
        LocalStorageService.instance.getValue(kDouyuNicknameKey, "") as String? ??
            "";
    hasCookie.value = cookie.isNotEmpty;
    setSite();
    _scheduleRenew();
    super.onInit();
  }

  void setSite() {
    DouyuSite.loginCookie = cookie.isNotEmpty ? cookie : null;
  }

  /// 手动设置 Cookie（用户粘贴）
  void setCookie(String value) {
    cookie = value.trim();
    LocalStorageService.instance
        .setValue(LocalStorageService.kDouyuCookie, cookie);
    hasCookie.value = cookie.isNotEmpty;
    setSite();
  }

  /// 扫码登录成功后设置 cookie + 昵称 + LTP0
  void setLoginResult({
    required String cookie,
    String? nickname,
    String? ltp0,
  }) {
    setCookie(cookie);
    if (nickname != null && nickname.isNotEmpty) {
      this.nickname.value = nickname;
      LocalStorageService.instance
          .setValue(kDouyuNicknameKey, nickname);
    }
    if (ltp0 != null && ltp0.isNotEmpty) {
      _ltp0 = ltp0;
      LocalStorageService.instance.setValue(kDouyuLtp0Key, ltp0);
      _lastRenewAt = DateTime.now();
      LocalStorageService.instance
          .setValue(kDouyuRenewAtKey, DateTime.now().millisecondsSinceEpoch);
      _scheduleRenew();
    }
  }

  void clearCookie() {
    cookie = "";
    _ltp0 = "";
    nickname.value = "";
    LocalStorageService.instance
        .setValue(LocalStorageService.kDouyuCookie, "");
    LocalStorageService.instance.setValue(kDouyuLtp0Key, "");
    LocalStorageService.instance.setValue(kDouyuNicknameKey, "");
    LocalStorageService.instance.setValue(kDouyuRenewAtKey, 0);
    hasCookie.value = false;
    _renewTimer?.cancel();
    setSite();
  }

  /// 安排下次自动续期
  void _scheduleRenew() {
    _renewTimer?.cancel();
    if (_ltp0.isEmpty) return;
    var last = _lastRenewAt;
    if (last == null) {
      var ts = LocalStorageService.instance.getValue(kDouyuRenewAtKey, 0);
      if (ts > 0) {
        last = DateTime.fromMillisecondsSinceEpoch(ts);
      }
    }
    last ??= DateTime.now();
    final next = last.add(_renewInterval);
    var delay = next.difference(DateTime.now());
    if (delay.isNegative) delay = const Duration(seconds: 5);
    Log.d("斗鱼 Cookie 将在 ${delay.inHours} 小时后自动续期");
    _renewTimer = Timer(delay, () async {
      await tryRenew();
    });
  }

  /// 尝试用 LTP0 续期；成功返回 true
  Future<bool> tryRenew() async {
    if (_ltp0.isEmpty) return false;
    Log.d("斗鱼 Cookie 自动续期中...");
    final newCookie = await DouyuLoginService.renewCookie(_ltp0);
    if (newCookie != null && newCookie.isNotEmpty) {
      setCookie(newCookie);
      _lastRenewAt = DateTime.now();
      LocalStorageService.instance
          .setValue(kDouyuRenewAtKey, DateTime.now().millisecondsSinceEpoch);
      Log.d("斗鱼 Cookie 续期成功");
      _scheduleRenew();
      return true;
    }
    Log.d("斗鱼 Cookie 续期失败，将在1天后重试");
    _renewTimer?.cancel();
    _renewTimer = Timer(const Duration(days: 1), () => tryRenew());
    return false;
  }

  @override
  void onClose() {
    _renewTimer?.cancel();
    super.onClose();
  }

  static const String kDouyuLtp0Key = "DouyuLtp0";
  static const String kDouyuNicknameKey = "DouyuNickname";
  static const String kDouyuRenewAtKey = "DouyuRenewAt";
}
