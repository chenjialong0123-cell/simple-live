import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';

/// 斗鱼账号密码登录。
/// 使用内置浏览器加载斗鱼官方登录页，用户在官方页面输入账号密码，
/// 密码不经过本应用代码，也不受斗鱼加密/验证码协议变化影响。
/// 登录成功后从浏览器的 Cookie 管理器读取 www.douyu.com 的登录 Cookie。
class DouyuWebLoginController extends BaseController {
  InAppWebViewController? webViewController;
  final CookieManager cookieManager = CookieManager.instance();

  /// 登录成功后用于提取 Cookie 的域名
  static const String _cookieDomain = "https://www.douyu.com";

  void onWebViewCreated(InAppWebViewController controller) {
    webViewController = controller;
    webViewController!.loadUrl(
      urlRequest: URLRequest(
        url: WebUri("https://passport.douyu.com/index/login"),
      ),
    );
  }

  void toQRLogin() async {
    await Get.toNamed(RoutePath.kDouyuQRLogin);
    Get.back();
  }

  void onLoadStop(InAppWebViewController controller, Uri? uri) async {
    if (uri == null) return;
    Log.d("斗鱼登录页跳转: ${uri.host}${uri.path}");
    // 登录成功后会跳回主站 www.douyu.com（不含 passport）
    if (uri.host == "www.douyu.com" &&
        !uri.path.contains("login") &&
        !uri.path.contains("passport")) {
      await tryExtractCookie();
    }
  }

  /// 从 Cookie 管理器提取登录 Cookie 并校验
  Future<bool> tryExtractCookie() async {
    try {
      var cookies = await cookieManager.getCookies(
        url: WebUri(_cookieDomain),
      );
      if (cookies.isEmpty) return false;
      // 必须包含 acf_uid 才算真正登录
      var uid = cookies.firstWhereOrNull((e) => e.name == "acf_uid");
      if (uid == null || uid.value.isEmpty) {
        return false;
      }
      var cookieStr = cookies.map((e) => "${e.name}=${e.value}").join("; ");
      Log.i("斗鱼网页登录获取到 Cookie（${cookies.length} 项）");
      var nickname = cookies
          .firstWhereOrNull((e) => e.name == "acf_nickname")
          ?.value;
      DouyuAccountService.instance.setLoginResult(
        cookie: cookieStr,
        nickname: nickname != null && nickname.isNotEmpty
            ? Uri.decodeComponent(nickname)
            : null,
        // 网页登录流程拿不到 LTP0，需重新扫码才能获得自动续期能力
        ltp0: null,
      );
      Get.back();
      return true;
    } catch (e) {
      Log.logPrint(e);
      return false;
    }
  }
}
