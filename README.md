# clg 的小火箭

`clg 的小火箭` 是一个 Flutter 跨平台代理客户端工程，包名为 `com.odt.rocket`。当前版本先完成单页客户端壳、配置导入、本地多配置管理和平台 VPN 通道骨架。

## 当前功能

- 单页主页：连接状态、当前配置、配置入口、配置列表。
- 支持导入 `clgrocket://profile?...` 远程配置链接。
- 支持扫码导入后台生成的二维码。
- 支持粘贴后台返回的配置 JSON。
- 支持保存多个配置并切换当前配置。
- Android 已接入 `VpnService` + `libbox`，会把导入的 sing-box JSON 交给原生层启动真实 tunnel。
- Flutter 与原生层通过 `com.odt.rocket/vpn` MethodChannel 通信。

## 配置导入格式

推荐后台二维码内容：

```text
clgrocket://profile?url=https%3A%2F%2F54.150.9.209%2Fapi%2Frocket%2Fprofiles%2F{profile_id}.json&token={one_time_token}
```

App 会拉取 `url` 指向的 JSON，并在请求时自动附加 `token`。

配置 JSON 结构：

```json
{
  "version": 1,
  "profile_id": "user-uuid-or-profile-id",
  "name": "owner",
  "updated_at": "2026-05-28T12:00:00+08:00",
  "core": "sing-box",
  "sing_box": {}
}
```

## 目录结构

```text
lib/
  main.dart
  models/
    rocket_profile.dart
    rocket_status.dart
  pages/
    home_page.dart
  services/
    profile_store.dart
    rocket_importer.dart
    rocket_vpn.dart

android/
  app/src/main/kotlin/com/odt/rocket/
    MainActivity.kt
    RocketVpnService.kt
```

## 运行

```bash
flutter pub get
flutter run
```

静态检查和测试：

```bash
dart format .
flutter analyze
flutter test
```

## 后续需要接入

当前 Android 已经接入 sing-box/libbox，点击连接会触发系统 VPN 授权，然后由 `RocketVpnService` 建立 TUN 并启动 sing-box 配置。后台也已经补了 `/api/rocket/profiles/{profile_id}.json` 配置接口和 `clgrocket://profile` 二维码入口。后续接入步骤：

1. iOS/macOS 增加 NetworkExtension Packet Tunnel target。
2. Windows/Linux 接入 TUN/Wintun helper。
3. HarmonyOS NEXT 需要单独评估原生 VPN 能力；当前工程已生成 ohos 目录。

## 平台限制

- 真 VPN 不能只靠 Flutter 完成，必须接平台原生 VPN 能力。
- iOS/macOS 真 VPN 发布需要 Apple NetworkExtension entitlement。
- Windows/Linux 真 VPN 涉及 TUN/驱动/管理员权限。
- 当前客户端不展示精确个人流量，需服务端启用用户级统计后再接入。
