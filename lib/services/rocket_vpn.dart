import 'dart:convert';
import 'dart:async';

import 'package:flutter/services.dart';

import '../models/rocket_profile.dart';
import '../models/rocket_status.dart';

class RocketVpn {
  RocketVpn() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'status') {
        final state =
            _stateFromString((call.arguments as Map?)?['state'] as String?);
        _controller.add(RocketVpnStatus(state: state));
      }
    });
  }

  static const _channel = MethodChannel('com.odt.rocket/vpn');
  final _controller = StreamController<RocketVpnStatus>.broadcast();

  Stream<RocketVpnStatus> get statuses => _controller.stream;

  Future<RocketVpnStatus> connect(RocketProfile profile) async {
    try {
      final config = _normalizeAndroidSingBoxConfig(profile.singBoxConfig);
      await _channel.invokeMethod<void>('connect', {
        'profileId': profile.id,
        'name': profile.name,
        'configJson': jsonEncode(config),
      });
      return const RocketVpnStatus(state: RocketConnectionState.connected);
    } on MissingPluginException {
      return const RocketVpnStatus(
        state: RocketConnectionState.unsupported,
        message: '当前平台 VPN 原生层尚未接入',
      );
    } on PlatformException catch (error) {
      if (error.code == 'core_not_ready') {
        return RocketVpnStatus(
          state: RocketConnectionState.unsupported,
          message: error.message ?? 'VPN 核心待接入',
        );
      }
      return RocketVpnStatus(
        state: RocketConnectionState.error,
        message: error.message ?? '连接失败',
      );
    }
  }

  Future<RocketVpnStatus> disconnect() async {
    try {
      await _channel.invokeMethod<void>('disconnect');
      return const RocketVpnStatus(state: RocketConnectionState.disconnected);
    } on MissingPluginException {
      return const RocketVpnStatus(state: RocketConnectionState.disconnected);
    } on PlatformException catch (error) {
      return RocketVpnStatus(
        state: RocketConnectionState.error,
        message: error.message ?? '断开失败',
      );
    }
  }

  Future<void> requestNotificationPermission() async {
    try {
      await _channel.invokeMethod<void>('requestNotificationPermission');
    } on MissingPluginException {
      return;
    }
  }

  void dispose() {
    _controller.close();
  }

  RocketConnectionState _stateFromString(String? value) {
    switch (value) {
      case 'connecting':
        return RocketConnectionState.connecting;
      case 'connected':
        return RocketConnectionState.connected;
      case 'disconnecting':
        return RocketConnectionState.disconnecting;
      case 'error':
        return RocketConnectionState.error;
      case 'unsupported':
        return RocketConnectionState.unsupported;
      default:
        return RocketConnectionState.disconnected;
    }
  }

  Map<String, dynamic> _normalizeAndroidSingBoxConfig(
    Map<String, dynamic> original,
  ) {
    final config = jsonDecode(jsonEncode(original)) as Map<String, dynamic>;
    final dns = config['dns'];
    if (dns is Map<String, dynamic>) {
      final servers = dns['servers'];
      if (servers is List) {
        dns['servers'] = servers.map((server) {
          if (server is! Map) return server;
          final item = Map<String, dynamic>.from(server);
          final tag = item['tag']?.toString();
          final type = item['type']?.toString();
          final address = item['server']?.toString();
          if (tag == 'cloudflare' || (type == 'udp' && address == '1.1.1.1')) {
            return {
              'type': 'https',
              'tag': tag ?? 'cloudflare',
              'server': '1.1.1.1',
              'server_port': 443,
              'path': '/dns-query',
              if (item['detour'] != null) 'detour': item['detour'],
              'tls': {
                'enabled': true,
                'server_name': 'cloudflare-dns.com',
              },
            };
          }
          return item;
        }).toList();
      }
      dns['final'] = dns['final'] ?? 'cloudflare';
      dns['strategy'] = 'ipv4_only';
    }

    final inbounds = config['inbounds'];
    if (inbounds is List) {
      for (final inbound in inbounds) {
        if (inbound is Map && inbound['type'] == 'tun') {
          inbound['mtu'] = 1400;
          inbound['auto_route'] = true;
          inbound['strict_route'] = false;
        }
      }
    }
    final route = config['route'];
    if (route is Map) {
      route['auto_detect_interface'] = false;
    }
    return config;
  }
}
