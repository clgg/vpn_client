enum RocketConnectionState {
  disconnected,
  connecting,
  connected,
  disconnecting,
  error,
  unsupported,
}

class RocketVpnStatus {
  const RocketVpnStatus({
    required this.state,
    this.message = '',
  });

  final RocketConnectionState state;
  final String message;

  bool get canConnect =>
      state == RocketConnectionState.disconnected ||
      state == RocketConnectionState.error ||
      state == RocketConnectionState.unsupported;
  bool get canDisconnect =>
      state == RocketConnectionState.connected ||
      state == RocketConnectionState.connecting;

  String get label {
    switch (state) {
      case RocketConnectionState.disconnected:
        return '未连接';
      case RocketConnectionState.connecting:
        return '连接中';
      case RocketConnectionState.connected:
        return '已连接';
      case RocketConnectionState.disconnecting:
        return '断开中';
      case RocketConnectionState.error:
        return '连接失败';
      case RocketConnectionState.unsupported:
        return '待接入';
    }
  }
}
