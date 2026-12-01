import 'package:bravia_remote/domain/entities/tv_device.dart';
import 'package:bravia_remote/domain/services.dart';

class InMemoryDeviceRepository implements TvDeviceRepository {
  final Map<String, TvDevice> devices = {};

  @override
  Future<List<TvDevice>> all() async => devices.values.toList();

  @override
  Future<void> remove(String id) async => devices.remove(id);

  @override
  Future<void> save(TvDevice device) async => devices[device.id] = device;
}
