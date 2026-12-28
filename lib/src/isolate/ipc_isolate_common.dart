import '../pipe/ipc_message.dart';
import 'ipc_isolate_registry.dart';

// ----------------------------------------------------------------------------
/// Internal task ID counter.
int _ipcIsolateInternalTaskIdCounter = 1000;

// ----------------------------------------------------------------------------
/// The preferred definition for a child isolate worker method.
/// While traditional method definition (ie. void Function(List args) is also supported.
typedef IpcIsolateWorkerMethod = dynamic Function(IpcIsolateWorker worker);

// ----------------------------------------------------------------------------
/// [IpcMessageHandler] function definition for handling messages between parent and isolate worker
/// If message handler returns false, subsequent message handlers are not called.
typedef IpcMessageHandler = dynamic Function(IpcMessage msg);

// ----------------------------------------------------------------------------
/// [IpcIsolateProgressCallback] provides updates to parent caller on progress of spawned isolate task.
/// [percentage] - (Optional) percentage of isolate task completed
/// [activity] - (Optional) current activity being performed
/// [detail] - (Optional) additional information regarding the activity
/// [data] - (Optional) data the background isolate task wants to send to the parent caller
typedef IpcIsolateProgressCallback = void Function(
  double? percentage,
  String? activity,
  String? detail,
  dynamic data,
);

// ----------------------------------------------------------------------------
/// [IpcVoidCallback] a basic callback function definition.
typedef IpcVoidCallback = dynamic Function();

// ----------------------------------------------------------------------------
/// Basic task information (ie. name, method, arguments) derived from [IpcTaskDetail].
/// The id is dynamically generated in [IpcTaskDetail].
class IpcTaskInfo {
  /// [IpcTaskInfo] constructor that provides basic information about the task
  IpcTaskInfo({required this.id, this.name, this.method, required this.args}) {
    // if workerTask address is not provided, lookup registry
    method ??= ipcIsolateTaskRegistry.getMethod(name);
  }

  /// id of task
  final int id;

  /// (Optional) name of task
  final String? name;

  /// Method of task (if not set, it is obtained from registry)
  // late IpcIsolateWorkerMethod? method;
  late dynamic method;

  /// Arguments/Parameters
  final List<dynamic> args;

  /// Check whether the task has a valid method
  bool get isValid => (method != null);
}

// ----------------------------------------------------------------------------
/// Detail information for the tasks, including callbacks for on start, on progress, on message, and on finish events.
/// A task ID is dynamically generated and assigned to the task detail.
class IpcTaskDetail {
  /// Constructor for [IpcTaskDetail].  It provides necessary information for [IpcIsolateExecutor]
  /// to spawn an isolate and establish bidirectional communication between parent and child isolate.
  IpcTaskDetail({
    this.name,
    this.method,
    this.args = const [],
    this.onStart,
    this.onProgress,
    this.onMessage,
    this.onFinish,
  }) {
    method ??= ipcIsolateTaskRegistry.getMethod(name);
  }

  /// Internal Task Identifier
  final int id = ++_ipcIsolateInternalTaskIdCounter;

  /// Name or alias of task
  final String? name;

  /// Global method/function pointer of task
  // late IpcIsolateWorkerMethod? method;
  late dynamic method;

  /// Arguments for task
  final List<dynamic> args;

  /// Invoked when task is started in child isolate.
  final IpcVoidCallback? onStart;

  /// Invoked when task is finished in child isolate.
  final IpcVoidCallback? onFinish;

  /// On progress update callback
  final IpcIsolateProgressCallback? onProgress;

  /// On message received callback
  final dynamic Function(IpcMessage msg)? onMessage;

  /// Check if method is
  bool get isMethodValid => (method != null);
}

/// Isolate tasks uses IpcIsolateWorker interface to check status and communicate
/// back to the parent caller of the task/process.
abstract interface class IpcIsolateWorker {
  /// Basic task information (ie. id, name, method, and arguments (args).
  IpcTaskInfo get task;

  /// Check if parent requested child task to cancel.  If so, an [IpcIsolateCancelledException]
  /// is thrown immediately.  Call this method periodically while perform task to allow parent
  /// to abort a running task.
  void checkCancellation();

  /// Check if parent requested child task to cancel.  An exception is NOT thrown, child task
  /// should try to exit cleanly.
  bool get isCancelled;

  /// Send parent notification that child decided to cancel operation (usually due to some
  /// application specific condition).
  void sendCancelled();

  /// Send parent an error/exceptionc.  Notifying the parent that child has encountered an error
  /// and has aborted.
  void sendError(dynamic e);

  /// Send progress information to parent
  /// [percentage] A number between 0.0 to 1.0 indicating percentage of task completed (ie. 0.25 = 25%)
  /// [activity] Application-specific activity the child task is currently performing.
  /// [detail] Any additional human-readable information the child task wants to send to the parent
  /// [userdata] Any application-specific data or intermediate data/result the child wants to send to the parent
  void sendProgress(
    double percentage,
    String activity, [
    String? detail,
    dynamic userdata,
  ]);

  /// Send an IPC message to the parent.
  /// [msg] IPC message contain type and dynamic data.
  void sendMessage(IpcMessage msg);

  /// Send result of task, notifying the parent that the task has completed with result
  /// [result] A result object containing return code, status message, timestamp, and resulting data.
  void sendResult(IpcIsolateResult result);

  /// Check if messages are being queued if there are no message handlers registered.
  bool get queueMessages;

  /// Set whether messages should be queued if there are no message handlers registered.
  set queueMessages(bool flag);

  /// register a message handler to handle incoming messages from parent
  Future<bool> registerMessageHandler(IpcMessageHandler handler);

  /// unregister a message handler
  void unregisterMessageHandler(IpcMessageHandler handler);

  /// clear all message handlers
  void clearMessageHandlers();
}

/// [IpcIsolateResult] contains the result code, status message and resulting data from the spawned isolate task
class IpcIsolateResult {
  /// [IpcIsolateResult] constructor
  /// [rc] - (int) result code.  Typically 0 means success, and any non-zero value means a some user-defined error code
  /// [status] - (String) human-readable status message (ie. OK, Failed, etc...)
  /// [data] - (dynamic) user-defined result from isolate task completion
  IpcIsolateResult({this.rc, this.status, this.data});

  /// An application specific result code.  Typically 0 means success, and any
  /// non-zero value means a some user-defined error code.
  int? rc;

  /// An application specific status message.
  String? status;

  /// Timestamp when result was generated.
  final DateTime timestamp = DateTime.now();

  /// Application specific data containing actual result data from the child task.
  dynamic data;

  /// Check if the result does not contain data (or is void).
  /// This may occur if a task completed w/o returning any result, error or cancellation information.
  bool get isNonResult => (rc == null && status == null && data == null);
}

/// An general-purpose IPC Exception
class IpcException implements Exception {
  /// Exception message text.
  final String message;

  /// Constructor of general-purpose IPC Exception.
  IpcException([this.message = 'Requested IPC operation failed.']);

  /// String representation of exception
  @override
  String toString() => message;
}

/// An exception indicating the worker isolate cancelled it's operations
class IpcIsolateCancelledException implements Exception {
  /// Cancellation message text.
  final String message;

  /// Constructor of Isolate cancellation exception
  IpcIsolateCancelledException([
    this.message = 'Isolate background processing cancelled',
  ]);

  /// String representation of exception
  @override
  String toString() => message;
}
