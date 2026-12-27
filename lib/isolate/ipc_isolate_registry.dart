
import 'ipc_isolate_common.dart';

/// [gIpcIsolateTaskMapper] is a global instance of [_IpcIsolateTaskRegistry]
/// parent and isolate must register their isolate task global function entry
/// points before starting an isolate via [IpcIsolateProcess].
// ignore: library_private_types_in_public_api
_IpcIsolateTaskRegistry ipcIsolateTaskRegistry = _IpcIsolateTaskRegistry();

/// [_IpcIsolateTaskRegistry] manage task registration
class _IpcIsolateTaskRegistry {
  _IpcIsolateTaskRegistry();

  final Map<String, IpcIsolateWorkerMethod> _taskMap =  { };

  /// Register a name to a global / static / isolate-compliant method
  void register(String name, IpcIsolateWorkerMethod method) {
    _taskMap[name] = method;
  }

  /// Unregister a named method
  void unregister(String name) {
    _taskMap.remove(name);
  }

  /// Get method referenced by name
  IpcIsolateWorkerMethod? getMethod(String? name) {
    return name != null ? _taskMap[name] : null;
  }

  /// Get list of entries in the registry
  Iterable<MapEntry<String,IpcIsolateWorkerMethod>> get entries => _taskMap.entries;
}