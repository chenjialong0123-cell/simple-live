import 'dart:async';

import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/log.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/douyu_login_service.dart';

enum DouyuQRStatus { loading, unscanned, scanned, expired, failed }

class DouyuQRLoginController extends GetxController {
  @override
  void onInit() {
    loadQRCode();
    super.onInit();
  }

  Timer? timer;
  var qrcodeUrl = "".obs;
  var qrcodeKey = "";
  Rx<DouyuQRStatus> qrStatus = DouyuQRStatus.loading.obs;
  var errorMsg = "".obs;

  Future<void> loadQRCode() async {
    try {
      qrStatus.value = DouyuQRStatus.loading;
      errorMsg.value = "";
      final session = await DouyuLoginService.generateQRCode();
      qrcodeKey = session.code;
      qrcodeUrl.value = session.qrUrl;
      qrStatus.value = DouyuQRStatus.unscanned;
      startPoll();
    } catch (e) {
      Log.logPrint(e);
      errorMsg.value = e.toString();
      qrStatus.value = DouyuQRStatus.failed;
    }
  }

  void startPoll() {
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 3), (_) => pollQRStatus());
  }

  Future<void> pollQRStatus() async {
    if (qrcodeKey.isEmpty) return;
    try {
      final result = await DouyuLoginService.pollQRCode(qrcodeKey);
      switch (result.state) {
        case DouyuQRState.success:
          timer?.cancel();
          DouyuAccountService.instance.setLoginResult(
            cookie: result.cookie ?? "",
            nickname: result.nickname,
            ltp0: result.ltp0,
          );
          SmartDialog.showToast(
            "斗鱼登录成功${result.nickname != null ? '：${result.nickname}' : ''}",
          );
          Get.back();
          break;
        case DouyuQRState.scanned:
          qrStatus.value = DouyuQRStatus.scanned;
          break;
        case DouyuQRState.waiting:
          break;
        case DouyuQRState.expired:
        case DouyuQRState.rejected:
          timer?.cancel();
          qrStatus.value = DouyuQRStatus.expired;
          errorMsg.value = result.msg.isNotEmpty ? result.msg : "二维码已失效";
          break;
        case DouyuQRState.failed:
          timer?.cancel();
          qrStatus.value = DouyuQRStatus.failed;
          errorMsg.value = result.msg;
          break;
      }
    } catch (e) {
      Log.logPrint(e);
      // 换票阶段的异常（如回调链异常、未拿到 Cookie）说明本次扫码无法完成，
      // 直接结束轮询并提示，避免界面卡在「已扫描请确认」让用户反复等待。
      final msg = e.toString();
      final isExchangeError = msg.contains("回调") ||
          msg.contains("Cookie") ||
          msg.contains("登录链") ||
          msg.contains("终点");
      if (isExchangeError) {
        timer?.cancel();
        qrStatus.value = DouyuQRStatus.failed;
        errorMsg.value = msg.replaceAll("Exception:", "").trim();
      }
      // 其余（网络抖动等）不中断，等下次轮询
    }
  }

  @override
  void onClose() {
    timer?.cancel();
    super.onClose();
  }
}
