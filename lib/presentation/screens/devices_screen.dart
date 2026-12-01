import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/entities/tv_device.dart';
import 'discovery_screen.dart';
import 'pairing_screen.dart';
import 'remote_screen.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

enum _Action { repair, remove }

class _DevicesScreenState extends State<DevicesScreen> {
  Future<List<TvDevice>>? _devices;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devices ??= context.deps.devices.all();
  }

  void _reload() => setState(() => _devices = context.deps.devices.all());

  void _connect(TvDevice device) {
    unawaited(context.deps.connection.connect(device));
    unawaited(
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const RemoteScreen()),
        (_) => false,
      ),
    );
  }

  Future<void> _remove(TvDevice device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${device.name}?'),
        content: const Text(
          'This phone will forget the TV. To use it again you will need to pair again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final deps = context.deps;
    if (deps.connection.state.device?.id == device.id) await deps.connection.disconnect();
    await deps.devices.remove(device.id);
    _reload();
  }

  Future<void> _onAction(TvDevice device, _Action action) async {
    switch (action) {
      case _Action.repair:
        await Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => PairingScreen(endpoint: device.endpoint)));
        _reload();
      case _Action.remove:
        await _remove(device);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeId = context.deps.connection.state.device?.id;
    return Scaffold(
      appBar: AppBar(title: const Text('Paired TVs')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const DiscoveryScreen())),
        icon: const Icon(Icons.add),
        label: const Text('Add TV'),
      ),
      body: FutureBuilder<List<TvDevice>>(
        future: _devices,
        builder: (context, snapshot) {
          final devices = snapshot.data;
          if (devices == null) return const Center(child: CircularProgressIndicator());
          if (devices.isEmpty) return const Center(child: Text('No paired TVs yet.'));
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final device in devices)
                ListTile(
                  leading: Icon(device.id == activeId ? Icons.tv : Icons.tv_outlined),
                  title: Text(device.name),
                  subtitle: Text('${device.host}${device.id == activeId ? ' · current' : ''}'),
                  onTap: () => _connect(device),
                  trailing: PopupMenuButton<_Action>(
                    tooltip: 'Options',
                    onSelected: (action) => _onAction(device, action),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: _Action.repair, child: Text('Pair again')),
                      PopupMenuItem(value: _Action.remove, child: Text('Remove')),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
