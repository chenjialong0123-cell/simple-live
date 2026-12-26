import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:simple_live_app/modules/mine/account/douyu/account_scan_controller.dart';
import 'package:simple_live_app/modules/sync/local_sync/scan_qr/sync_scan_qr_page.dart';
import 'package:simple_live_app/routes/route_path.dart';

/// 斗鱼「扫码登录」统一入口页。
/// 默认展示扫码界面，右上角可切换为「出示二维码」，两端无需区分角色。
class DouyuAccountScanPage extends GetView<DouyuAccountScanController> {
  const DouyuAccountScanPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('斗鱼扫码登录'),
        actions: [
          // 一键切换为「出示二维码」（另一端扫本机的码）
          TextButton.icon(
            onPressed: () =>
                Get.offAndToNamed(RoutePath.kDouyuAccountQr),
            icon: const Icon(Icons.qr_code),
            label: const Text('出示二维码'),
          ),
          IconButton(
            onPressed: () => controller.qrController?.toggleFlash(),
            icon: const Icon(Icons.flash_on),
          ),
          IconButton(
            onPressed: () => controller.qrController?.flipCamera(),
            icon: const Icon(Icons.flip_camera_android),
          ),
        ],
      ),
      body: Stack(
        children: [
          QRView(
            key: controller.qrKey,
            onQRViewCreated: controller.onQRViewCreated,
          ),
          const ScanRectangle(),
          // 局域网推送失败时，展示内嵌登录态的备用二维码让对方扫
          Obx(
            () => controller.fallbackQr.value.isEmpty
                ? const SizedBox.shrink()
                : _buildFallbackOverlay(),
          ),
          Positioned(
            bottom: 24,
            left: 16,
            right: 16,
            child: Obx(
              () => controller.busy.value
                  ? const Center(child: CircularProgressIndicator())
                  : controller.fallbackQr.value.isNotEmpty
                      ? const SizedBox.shrink()
                      : const Text(
                          '扫描另一台设备「扫码登录」里出示的二维码\n'
                          '（本机已登录则授权给对方，未登录则从对方获取账号）',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFallbackOverlay() {
    return Container(
      color: Colors.white,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '两台设备无法直连',
            style: TextStyle(fontSize: 18, color: Colors.black87),
          ),
          const SizedBox(height: 12),
          const Text(
            '请让另一台设备扫描下面的二维码即可登录（无需网络）',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colors.black54),
          ),
          const SizedBox(height: 20),
          QrImageView(
            data: controller.fallbackQr.value,
            version: QrVersions.auto,
            backgroundColor: Colors.white,
            size: 240,
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: controller.clearFallback,
            child: const Text('返回扫码'),
          ),
        ],
      ),
    );
  }
}
