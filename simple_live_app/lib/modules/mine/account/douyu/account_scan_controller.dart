import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';
import 'package:simple_live_app/app/controller/base_controller.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_app/services/douyu_account_transfer_service.dart';

/// 斗鱼账号扫码控制器。
///
/// 不区分「我出码/我扫码」模式：扫到码后按 payload.type 自动处理，
/// 模拟斗鱼客户端的扫码登录体验——两端谁已登录都能用同一个入口。
/// - offer  码（已登录设备出的）：本机拉取登录态完成登录
/// - request 码（未登录设备出的）：本机已登录时把登录态推送过去
class DouyuAccountScanController extends BaseController {
  final GlobalKey qrKey = GlobalKey(debugLabel: 'DouyuAccountQR');
  QRViewController? qrController;
  StreamSubscription<Barcode>? barcodeStreamSubscription;
  bool _handled = false;
  var busy = false.obs;

  void onQRViewCreated(QRViewController controller) {
    qrController = controller;
    barcodeStreamSubscription =
        qrController!.scannedDataStream.listen((scanData) async {
      if (_handled || busy.value) return;
      final code = scanData.code ?? '';
      if (code.isEmpty) return;
      final payload = DouyuAccountQRPayload.decode(code);
      if (payload == null) return; // 不是本协议的码，忽略继续扫

      _handled = true;
      busy.value = true;
      await controller.pauseCamera();
      await _handlePayload(payload);
      busy.value = false;
      if (!_handled) {
        await controller.resumeCamera();
      }
    });
  }

  /// 网络推送失败时生成的内嵌备用码（供对方扫）
  var fallbackQr = "".obs;

  Future<void> _handlePayload(DouyuAccountQRPayload payload) async {
    final service = DouyuAccountTransferService.instance;
    final logged = DouyuAccountService.instance.hasCookie.value;
    bool ok = false;
    String? error;

    if (payload.type == 'offer') {
      // 扫到已登录设备出的码 → 拉取登录态登录本机
      SmartDialog.showLoading(msg: "正在获取登录态...");
      ok = await service.acceptOffer(payload);
      SmartDialog.dismiss();
      if (!ok) error = '获取登录态失败，请确认二维码有效且两台设备可连通';
    } else if (payload.type == 'request') {
      // 扫到待登录设备出的码 → 本机已登录时授权过去
      if (!logged) {
        error = '本机尚未登录斗鱼，无法授权；请先在已登录设备上操作';
      } else {
        SmartDialog.showLoading(msg: "正在授权...");
        ok = await service.authorizeRequest(payload);
        SmartDialog.dismiss();
        if (!ok) {
          // 局域网推送失败：生成内嵌登录态的备用码，让对方扫这个码即可
          fallbackQr.value = await service.buildEmbeddedFallbackQr();
          error = '两台设备无法直连，已生成备用二维码，请让对方扫描本机屏幕';
        }
      }
    } else {
      error = '无法识别的二维码';
    }

    if (ok) {
      SmartDialog.showToast(payload.type == 'offer'
          ? '斗鱼账号登录成功'
          : '已授权其他设备登录');
      Get.back(result: true);
    } else if (fallbackQr.value.isNotEmpty) {
      // 保留在本页展示备用码，不关闭页面
      SmartDialog.showToast(error ?? '扫码失败');
      _handled = false;
    } else {
      SmartDialog.showToast(error ?? '扫码失败');
      _handled = false; // 允许重新扫
    }
  }

  /// 关闭备用码展示，回到扫码
  void clearFallback() {
    fallbackQr.value = "";
    _handled = false;
    qrController?.resumeCamera();
  }

  @override
  void onClose() {
    barcodeStreamSubscription?.cancel();
    super.onClose();
  }
}
