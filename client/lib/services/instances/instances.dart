import 'package:client/models/instances.dart';
import 'package:client/repositories/instances/instances.dart';
import 'package:client/services/sessions/sessions.dart';
import 'package:db_driver/db_driver.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'instances.g.dart';

@Riverpod(keepAlive: true)
class InstancesServices extends _$InstancesServices {
  @override
  int build() {
    return 1;
  }

  void _invalidateSelf() {
    state++;
  }

  void addInstance(InstanceModel instance) {
    final repo = ref.read(instanceRepoProvider);
    repo.add(instance);
    _invalidateSelf();
  }

  InstanceModel? getInstanceById(InstanceId instanceId) {
    final repo = ref.read(instanceRepoProvider);
    return repo.getInstanceById(instanceId);
  }

  InstanceModel? getInstanceByName(String name) {
    final repo = ref.read(instanceRepoProvider);
    return repo.getInstanceByName(name);
  }

  void updateInstance(InstanceModel instance) {
    final repo = ref.read(instanceRepoProvider);
    repo.update(instance);
    _invalidateSelf();
  }

  Future<void> deleteInstance(InstanceId id) async {
    await ref.read(sessionsServicesProvider.notifier).deleteSessionByInstance(id);
    final repo = ref.read(instanceRepoProvider);
    repo.delete(id);
    _invalidateSelf();
  }

  bool isInstanceExist(String name) {
    final repo = ref.read(instanceRepoProvider);
    return repo.isInstanceExist(name);
  }

  InstanceListModel instances(String key, {int? pageNumber, int? pageSize}) {
    final repo = ref.read(instanceRepoProvider);
    return repo.isntances(key, pageNumber: pageNumber, pageSize: pageSize);
  }

  void addActiveInstance(InstanceId instanceId, {DatabaseRef? schema}) async {
    ref.read(instanceRepoProvider).addActiveInstance(instanceId);
    if (schema != null) {
      ref.read(instanceRepoProvider).addInstanceActiveSchema(instanceId, schema);
      _invalidateSelf();
    }
  }

  List<InstanceModel> activeInstances() {
    final repo = ref.read(instanceRepoProvider);
    return repo.getActiveInstances(5);
  }

  Future<InstanceMetadataModel> getMetadata(InstanceId instanceId) async {
    return await ref.read(instanceRepoProvider).getMetadata(instanceId);
  }

  Future<void> refreshMetadata(InstanceId instanceId) async {
    await ref.read(instanceRepoProvider).refreshMetadata(instanceId);
  }
}

@Riverpod(keepAlive: true)
class InstancesNotifier extends _$InstancesNotifier {
  @override
  PaginationInstanceListModel build() {
    ref.watch(instancesServicesProvider);
    return instances("", pageNumber: 1, pageSize: 10);
  }

  PaginationInstanceListModel instances(String key, {int pageNumber = 1, int pageSize = 10}) {
    final instances = ref
        .read(instancesServicesProvider.notifier)
        .instances(
          key,
          pageNumber: pageNumber,
          pageSize: pageSize,
        );
    return PaginationInstanceListModel(
      instances: instances,
      key: key,
      currentPage: pageNumber,
      pageSize: pageSize,
    );
  }

  void changePage(String key, {int pageNumber = 1, int pageSize = 10}) {
    state = instances(key, pageNumber: pageNumber, pageSize: pageSize);
  }
}
