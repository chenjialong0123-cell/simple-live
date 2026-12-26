import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/douyu_account_transfer_service.dart';

/// 斗鱼账号出码控制器。
/// - 已登录设备：生成 offer 码供其他设备扫码登录
/// - 未登录设备：生成 request 码，等待已登录设备扫码授权
class DouyuAccountQrController extends BaseController {
  var qrData = "".obs;
  var loading = true.obs;
  var isEmbedded = false.obs;

  /// 是否用内嵌模式（把登录态直接编码进二维码，不同局域网也能用）
  bool get canEmbedded => DouyuAccountService.instance.hasCookie.value;

  @override
  void onInit() {
    buildQr(embedded: false);
    super.onInit();
  }

  Future<void> buildQr({required bool embedded}) async {
    loading.value = true;
    try {
      final service = DouyuAccountTransferService.instance;
      final logged = DouyuAccountService.instance.hasCookie.value;
      isEmbedded.value = embedded && logged;
      final qr = logged
          ? await service.buildOfferQr(includeEmbedded: isEmbedded.value)
          : await service.buildRequestQr();
      qrData.value = qr;
    } catch (e) {
      Log.logPrint(e);
      SmartDialog.showToast('生成二维码失败：$e');
    } finally {
      loading.value = false;
    }
  }

  /// 切换局域网 / 内嵌模式
  void toggleEmbedded(bool value) {
    buildQr(embedded: value);
  }

  /// 已登录设备：直接去扫未登录设备的码来授权
  void toAuthorizeScan() {
    Get.back();
  }
}
