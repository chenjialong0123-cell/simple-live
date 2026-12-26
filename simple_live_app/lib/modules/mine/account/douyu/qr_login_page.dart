import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/mine/account/douyu/qr_login_controller.dart';

class DouyuQRLoginPage extends GetView<DouyuQRLoginController> {
  const DouyuQRLoginPage({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("斗鱼账号登录")),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Center(
            child: Obx(() {
              switch (controller.qrStatus.value) {
                case DouyuQRStatus.loading:
                  return const CircularProgressIndicator();
                case DouyuQRStatus.failed:
                case DouyuQRStatus.expired:
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        controller.qrStatus.value == DouyuQRStatus.expired
                            ? "二维码已失效"
                            : "二维码加载失败",
                      ),
                      if (controller.errorMsg.value.isNotEmpty)
                        Padding(
                          padding: AppStyle.edgeInsetsA12,
                          child: Text(
                            controller.errorMsg.value,
                            style: const TextStyle(fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      TextButton(
                        onPressed: controller.loadQRCode,
                        child: const Text("刷新二维码"),
                      ),
                    ],
                  );
                default:
                  return Column(
                    children: [
                      ClipRRect(
                        borderRadius: AppStyle.radius12,
                        child: QrImageView(
                          data: controller.qrcodeUrl.value,
                          version: QrVersions.auto,
                          backgroundColor: Colors.white,
                          size: 200.0,
                          padding: AppStyle.edgeInsetsA12,
                        ),
                      ),
                      AppStyle.vGap8,
                      Visibility(
                        visible:
                            controller.qrStatus.value == DouyuQRStatus.scanned,
                        child: const Text("已扫描，请在手机上确认登录"),
                      ),
                    ],
                  );
              }
            }),
          ),
          const Padding(
            padding: AppStyle.edgeInsetsA24,
            child: Text(
              "请使用斗鱼手机客户端扫描二维码登录\n"
              "登录后可观看蓝光/原画，且不会因签名过期中断",
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
