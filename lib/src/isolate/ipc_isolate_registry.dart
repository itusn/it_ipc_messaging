import 'ipc_isolate_common.dart';

/// A global instance of [IpcIsolateTaskRegistry].
///
/// A parent may register names of isolate method entry-points with the registry,
/// and refer to the when starting a child isolate via [IpcIsolateExecutor] using
/// name only.  The [IpcIsolateExecutor] will automatically check registry for
/// the corresponding method.  If the parent does not know the method entry point,
/// the child isolate (ie worker process) will check the method entry point on it's
/// end.  If the method entry point is not found, the task will complete with void
/// result.
IpcIsolateTaskRegistry ipcIsolateTaskRegistry = IpcIsolateTaskRegistry();

/// [IpcIsolateTaskRegistry] manage isolate method registration so they
/// may be easily referred to using a human-friendly name.
class IpcIsolateTaskRegistry {
  /// Constructor for isolate method name registry.
  IpcIsolateTaskRegistry();

  final Map<String, IpcIsolateWorkerMethod> _taskMap = {};

  /// Register a name to a global / static / isolate-compliant method
  /// [name] name or alias of the method
  /// [method] entry-point of the isolate method
  void register(String name, IpcIsolateWorkerMethod method) {
    _taskMap[name] = method;
  }

  /// Unregister a named method
  /// [name] name or alias of the method
  void unregister(String name) {
    _taskMap.remove(name);
  }

  /// Get method referenced by name
  /// [name] name or alias of the method
  IpcIsolateWorkerMethod? getMethod(String? name) {
    return name != null ? _taskMap[name] : null;
  }

  /// Get list of entries in the registry
  Iterable<MapEntry<String, IpcIsolateWorkerMethod>> get entries =>
      _taskMap.entries;
}
