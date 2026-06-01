import 'package:flutter/material.dart';

import '../models/rocket_profile.dart';
import '../models/rocket_status.dart';
import '../services/profile_store.dart';
import '../services/rocket_importer.dart';
import '../services/rocket_vpn.dart';
import 'scanner_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _store = ProfileStore();
  final _importer = RocketImporter();
  final _vpn = RocketVpn();
  final _importController = TextEditingController();

  List<RocketProfile> _profiles = [];
  String? _selectedId;
  RocketVpnStatus _status =
      const RocketVpnStatus(state: RocketConnectionState.disconnected);
  bool _loading = true;
  bool _busy = false;

  RocketProfile? get _selectedProfile {
    for (final profile in _profiles) {
      if (profile.id == _selectedId) return profile;
    }
    return _profiles.isEmpty ? null : _profiles.first;
  }

  @override
  void initState() {
    super.initState();
    _load();
    _vpn.statuses.listen((status) {
      if (mounted) setState(() => _status = status);
    });
  }

  @override
  void dispose() {
    _importController.dispose();
    _vpn.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final profiles = await _store.loadProfiles();
    final selectedId = await _store.loadSelectedId();
    if (!mounted) return;
    setState(() {
      _profiles = profiles;
      _selectedId = profiles.any((profile) => profile.id == selectedId)
          ? selectedId
          : profiles.isEmpty
              ? null
              : profiles.first.id;
      _loading = false;
    });
  }

  Future<void> _save() async {
    await _store.saveProfiles(_profiles, selectedId: _selectedId);
  }

  Future<void> _importProfile() async {
    final input = _importController.text.trim();
    if (input.isEmpty) {
      _showMessage('请输入导入链接或配置 JSON');
      return;
    }
    setState(() => _busy = true);
    try {
      final profile = await _importer.importFromText(input);
      final next = [..._profiles];
      final index = next.indexWhere((item) => item.id == profile.id);
      if (index >= 0) {
        next[index] = profile;
      } else {
        next.add(profile);
      }
      setState(() {
        _profiles = next;
        _selectedId = profile.id;
        _importController.clear();
      });
      await _save();
      _showMessage('已导入 ${profile.name}');
    } catch (error) {
      _showMessage(error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect() async {
    final profile = _selectedProfile;
    if (profile == null) {
      _showMessage('请先导入配置');
      return;
    }
    setState(() {
      _busy = true;
      _status = const RocketVpnStatus(state: RocketConnectionState.connecting);
    });
    await _vpn.requestNotificationPermission();
    final status = await _vpn.connect(profile);
    if (!mounted) return;
    setState(() {
      _status = status;
      _busy = false;
    });
    if (status.message.isNotEmpty) {
      _showMessage(status.message);
    }
  }

  Future<void> _disconnect() async {
    setState(() {
      _busy = true;
      _status =
          const RocketVpnStatus(state: RocketConnectionState.disconnecting);
    });
    final status = await _vpn.disconnect();
    if (!mounted) return;
    setState(() {
      _status = status;
      _busy = false;
    });
  }

  Future<void> _deleteSelected() async {
    final profile = _selectedProfile;
    if (profile == null) return;
    setState(() {
      _profiles = _profiles.where((item) => item.id != profile.id).toList();
      _selectedId = _profiles.isEmpty ? null : _profiles.first.id;
    });
    await _save();
    _showMessage('已删除 ${profile.name}');
  }

  void _selectProfile(String id) {
    setState(() => _selectedId = id);
    _save();
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _selectedProfile;
    return Scaffold(
      appBar: AppBar(
        title: const Text('clg 的小火箭'),
        actions: [
          IconButton(
            tooltip: '刷新配置',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _StatusPanel(
                    status: _status,
                    profile: profile,
                    busy: _busy,
                    onConnect: _connect,
                    onDisconnect: _disconnect,
                  ),
                  const SizedBox(height: 14),
                  _ImportPanel(
                    controller: _importController,
                    busy: _busy,
                    onImport: _importProfile,
                    onScan: _scanProfile,
                  ),
                  const SizedBox(height: 14),
                  _ProfileList(
                    profiles: _profiles,
                    selectedId: _selectedId,
                    onSelect: _selectProfile,
                    onDelete: _profiles.isEmpty ? null : _deleteSelected,
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _scanProfile() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScannerPage()),
    );
    if (value == null || value.trim().isEmpty) return;
    _importController.text = value.trim();
    await _importProfile();
  }
}

class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.status,
    required this.profile,
    required this.busy,
    required this.onConnect,
    required this.onDisconnect,
  });

  final RocketVpnStatus status;
  final RocketProfile? profile;
  final bool busy;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final color = switch (status.state) {
      RocketConnectionState.connected => const Color(0xFF0F8A4B),
      RocketConnectionState.connecting ||
      RocketConnectionState.disconnecting =>
        const Color(0xFFB86E00),
      RocketConnectionState.error => const Color(0xFFC62828),
      RocketConnectionState.unsupported => const Color(0xFF64748B),
      RocketConnectionState.disconnected => const Color(0xFF334155),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFF102033),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.rocket_launch_rounded,
                      color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile?.name ?? '未选择配置',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        status.label,
                        style: TextStyle(
                            color: color, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy || !status.canConnect ? null : onConnect,
                    icon: const Icon(Icons.power_settings_new_rounded),
                    label: const Text('连接'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        busy || !status.canDisconnect ? null : onDisconnect,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('断开'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportPanel extends StatelessWidget {
  const _ImportPanel({
    required this.controller,
    required this.busy,
    required this.onImport,
    required this.onScan,
  });

  final TextEditingController controller;
  final bool busy;
  final VoidCallback onImport;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('配置入口',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: 'clgrocket://profile?... 或配置 JSON',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy ? null : onImport,
                    icon: const Icon(Icons.input_rounded),
                    label: const Text('导入'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : onScan,
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('扫码'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileList extends StatelessWidget {
  const _ProfileList({
    required this.profiles,
    required this.selectedId,
    required this.onSelect,
    required this.onDelete,
  });

  final List<RocketProfile> profiles;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('配置列表',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                IconButton(
                  tooltip: '删除当前配置',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
            if (profiles.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 22),
                child: Center(child: Text('暂无配置')),
              )
            else
              ...profiles.map(
                (profile) => Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _ProfileTile(
                    profile: profile,
                    selected: profile.id == selectedId,
                    onTap: () => onSelect(profile.id),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.profile,
    required this.selected,
    required this.onTap,
  });

  final RocketProfile profile;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE8F3EF) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? const Color(0xFF1F6B57) : const Color(0xFFD7E0E8),
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color:
                  selected ? const Color(0xFF1F6B57) : const Color(0xFF64748B),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    profile.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
