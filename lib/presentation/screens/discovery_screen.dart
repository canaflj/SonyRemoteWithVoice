import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../domain/endpoint_validation.dart';
import '../../domain/entities/tv_device.dart';
import 'pairing_screen.dart';

class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({super.key});

  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen> {
  Stream<List<TvEndpoint>>? _results;
  final TextEditingController _ip = TextEditingController();
  String? _ipError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _results ??= context.deps.discovery.discover();
  }

  @override
  void dispose() {
    _ip.dispose();
    super.dispose();
  }

  void _rescan() => setState(() => _results = context.deps.discovery.discover());

  void _pair(TvEndpoint endpoint) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => PairingScreen(endpoint: endpoint)));

  void _pairManual() {
    final host = _ip.text.trim();
    if (!isLocalIpv4(host)) {
      setState(() => _ipError = 'Enter the TV\'s local IP address, e.g. 192.168.1.25');
      return;
    }
    setState(() => _ipError = null);
    _pair(TvEndpoint(name: host, host: host));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Find your TV'),
      actions: [
        IconButton(onPressed: _rescan, icon: const Icon(Icons.refresh), tooltip: 'Search again'),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        StreamBuilder<List<TvEndpoint>>(
          stream: _results,
          builder: (context, snapshot) {
            final tvs = snapshot.data ?? const [];
            if (snapshot.hasError) {
              return const ListTile(
                leading: Icon(Icons.error_outline),
                title: Text('Automatic search is unavailable on this network.'),
                subtitle: Text('Enter the TV\'s IP address below.'),
              );
            }
            if (tvs.isEmpty) {
              return const ListTile(
                leading: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                title: Text('Searching for Android TVs…'),
                subtitle: Text('The TV must be on and on the same Wi-Fi network.'),
              );
            }
            return Column(
              children: [
                for (final tv in tvs)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.tv),
                      title: Text(tv.name),
                      subtitle: Text(tv.host),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _pair(tv),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 32),
        Text('Or enter the IP address', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'On the TV: Settings → Network & Internet → your Wi-Fi network.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _ip,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'TV IP address',
            hintText: '192.168.1.25',
            errorText: _ipError,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => _pairManual(),
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: _pairManual, child: const Text('Connect')),
      ],
    ),
  );
}
