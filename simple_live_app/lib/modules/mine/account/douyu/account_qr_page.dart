import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:simple_live_app/app/app_style.dart';
import 'package:simple_live_app/modules/mine/account/douyu/account_qr_controller.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';

class DouyuAccountQrPage extends GetView<DouyuAccountQrController> {
  const DouyuAccountQrPage({super.key});

  @override
  Widget build(BuildContext context) {
    final logged = DouyuAccountService.instance.hasCookie.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('斗鱼扫码登录 · 出示二维码'),
        actions: [
          // 切回扫码界面（另一端出码时，本机去扫）
          TextButton.icon(
            onPressed: () => Get.offAndToNamed(RoutePath.kDouyuAccountScan),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('去扫码'),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: AppStyle.edgeInsetsA24,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Obx(() {
                if (controller.loading.value) {
                  return const SizedBox(
                    height: 240,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (controller.qrData.value.isEmpty) {
                  return const SizedBox(
                    height: 240,
                    child: Center(child: Text('二维码生成失败')),
                  );
                }
                return ClipRRect(
                  borderRadius: AppStyle.radius12,
                  child: QrImageView(
                    data: controller.qrData.value,
                    version: QrVersions.auto,
                    backgroundColor: Colors.white,
                    size: 240,
                    padding: AppStyle.edgeInsetsA12,
                  ),
                );
              }),
              AppStyle.vGap12,
              Text(
                logged
                    ? '用另一台设备的 Simple Live 扫描此二维码，即可登录斗鱼账号'
                    : '用另一台已登录斗鱼的设备扫描此二维码，即可把账号登录到本机',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
              ),
              AppStyle.vGap8,
              if (logged)
                Obx(
                  () => SwitchListTile(
                    title: const Text('内嵌登录态（无需同一网络）'),
                    subtitle: const Text('把账号直接写进二维码，二维码会更密；'
                        '仅在两台设备无法连同一 WiFi 时开启'),
                    value: controller.isEmbedded.value,
                    onChanged: controller.toggleEmbedded,
                  ),
                ),
              if (!logged)
                const Padding(
                  padding: AppStyle.edgeInsetsA12,
                  child: Text(
                    '需要两台设备处于同一局域网（同一 WiFi）',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
