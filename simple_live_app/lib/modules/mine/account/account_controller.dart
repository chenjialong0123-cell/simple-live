import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:simple_live_app/app/utils.dart';
import 'package:simple_live_app/routes/route_path.dart';
import 'package:simple_live_app/services/bilibili_account_service.dart';
import 'package:simple_live_app/services/douyin_account_service.dart';
import 'package:simple_live_app/services/douyu_account_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

class AccountController extends GetxController {
  void bilibiliTap() async {
    if (BiliBiliAccountService.instance.logined.value) {
      var result = await Utils.showAlertDialog("确定要退出哔哩哔哩账号吗？", title: "退出登录");
      if (result) {
        BiliBiliAccountService.instance.logout();
      }
    } else {
      //AppNavigator.toBiliBiliLogin();
      bilibiliLogin();
    }
  }

  void bilibiliLogin() {
    Utils.showBottomSheet(
      title: "登录哔哩哔哩",
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Visibility(
            visible: Platform.isAndroid || Platform.isIOS,
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: const Text("Web登录"),
              subtitle: const Text("填写用户名密码登录"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                Get.toNamed(RoutePath.kBiliBiliWebLogin);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.qr_code),
            title: const Text("扫码登录"),
            subtitle: const Text("使用哔哩哔哩APP扫描二维码登录"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              Get.toNamed(RoutePath.kBiliBiliQRLogin);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text("Cookie登录"),
            subtitle: const Text("手动输入Cookie登录"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              doBiliBiliCookieLogin();
            },
          ),
        ],
      ),
    );
  }

  void doBiliBiliCookieLogin() async {
    var cookie = await Utils.showEditTextDialog(
      "",
      title: "请输入Cookie",
      hintText: "请输入Cookie",
    );
    if (cookie == null || cookie.isEmpty) {
      return;
    }
    BiliBiliAccountService.instance.setCookie(cookie);
    await BiliBiliAccountService.instance.loadUserInfo();
  }

  /// 斗鱼 Cookie 配置：登录后高码率（蓝光/原画）可拿到永不过期流
  void douyuTap() async {
    if (DouyuAccountService.instance.hasCookie.value) {
      _showDouyuAccountSheet();
    } else {
      douyuLogin();
    }
  }

  /// 已登录时的操作面板
  void _showDouyuAccountSheet() {
    Utils.showBottomSheet(
      title: "斗鱼账号",
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.person),
            title: Text(DouyuAccountService.instance.nickname.value.isNotEmpty
                ? DouyuAccountService.instance.nickname.value
                : "已登录"),
            subtitle: const Text("蓝光/原画不会因签名过期中断"),
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text("立即续期"),
            subtitle: const Text("使用长期凭证刷新登录状态"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              Get.back();
              SmartDialog.showLoading(msg: "续期中...");
              var ok = await DouyuAccountService.instance.tryRenew();
              SmartDialog.dismiss();
              SmartDialog.showToast(ok ? "续期成功" : "续期失败，请重新扫码登录");
            },
          ),
          ListTile(
            leading: const Icon(Icons.qr_code),
            title: const Text("扫码登录 / 授权其他设备"),
            subtitle: const Text("出示二维码让已登录设备扫码，或扫描其他设备"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              Get.toNamed(RoutePath.kDouyuAccountScan);
            },
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text("退出登录"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              Get.back();
              var result =
                  await Utils.showAlertDialog("确定要退出斗鱼账号吗？", title: "退出登录");
              if (result) {
                DouyuAccountService.instance.clearCookie();
                SmartDialog.showToast("已退出斗鱼账号");
              }
            },
          ),
        ],
      ),
    );
  }

  /// 未登录时的登录方式选择
  void douyuLogin() {
    Utils.showBottomSheet(
      title: "登录斗鱼",
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.qr_code),
            title: const Text("扫码登录"),
            subtitle: const Text("出示二维码让已登录设备扫码授权，或扫描其他设备"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              Get.toNamed(RoutePath.kDouyuAccountScan);
            },
          ),
          Visibility(
            visible: Platform.isAndroid || Platform.isIOS,
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: const Text("账号密码登录"),
              subtitle: const Text("在斗鱼官方页面登录（不支持自动续期）"),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Get.back();
                Get.toNamed(RoutePath.kDouyuWebLogin);
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.public),
            title: const Text("斗鱼官方扫码登录"),
            subtitle: const Text("使用斗鱼APP扫码（需斗鱼官方客户端）"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              Get.toNamed(RoutePath.kDouyuQRLogin);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text("Cookie 登录"),
            subtitle: const Text("手动粘贴浏览器 Cookie"),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Get.back();
              doDouyuCookieConfig();
            },
          ),
        ],
      ),
    );
  }

  void doDouyuCookieConfig() async {
    var cookie = await Utils.showEditTextDialog(
      DouyuAccountService.instance.cookie,
      title: "斗鱼 Cookie 登录",
      hintText: "粘贴斗鱼网页登录后的 acf_* Cookie",
    );
    if (cookie == null || cookie.isEmpty) {
      return;
    }
    DouyuAccountService.instance.setCookie(cookie);
    SmartDialog.showToast("斗鱼 Cookie 已保存，重新进入直播间生效");
  }

  void douyinTap() async {
    if (DouyinAccountService.instance.hasCookie.value) {
      var result = await Utils.showAlertDialog("确定要清除自定义 ttwid 吗？", title: "清除配置");
      if (result) {
        DouyinAccountService.instance.clearCookie();
        SmartDialog.showToast("已清除自定义 ttwid，将使用默认 ttwid");
      }
    } else {
      doDouyinCookieConfig();
    }
  }

  void doDouyinCookieConfig() {
    // 初始化文本框时，只显示 ttwid 的值部分
    var savedCookie = DouyinAccountService.instance.cookie;
    var displayText = savedCookie;
    if (savedCookie.startsWith('ttwid=')) {
      displayText = savedCookie.substring(6); // 去掉 "ttwid="
    }
    var controller = TextEditingController(text: displayText);

    Get.dialog(
      AlertDialog(
        title: const Text("配置抖音 ttwid"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "默认已内置有效的 ttwid，可观看所有画质（包括蓝光）。\n如有需要可自定义配置。",
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: "请粘贴 ttwid 值（留空则使用默认值）",
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () {
                  // 提取 ttwid 的值部分（去掉 "ttwid=" 前缀）
                  var defaultValue = DouyinSite.kDefaultCookie;
                  if (defaultValue.startsWith('ttwid=')) {
                    defaultValue = defaultValue.substring(6); // 去掉 "ttwid="
                  }
                  controller.text = defaultValue;
                },
                icon: const Icon(Icons.restore),
                label: const Text("恢复默认 ttwid"),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text("取消"),
          ),
          TextButton(
            onPressed: () {
              var input = controller.text.trim();
              Get.back();
              if (input.isEmpty) {
                DouyinAccountService.instance.clearCookie();
                SmartDialog.showToast("已清除自定义 Cookie，将使用默认 ttwid");
              } else {
                // 如果用户只输入了 ttwid 值，自动添加 "ttwid=" 前缀
                var cookie = input;
                if (!input.startsWith('ttwid=')) {
                  cookie = 'ttwid=$input';
                }
                DouyinAccountService.instance.setCookie(cookie);
                SmartDialog.showToast("ttwid 已保存");
              }
            },
            child: const Text("确定"),
          ),
        ],
      ),
    );
  }
}
