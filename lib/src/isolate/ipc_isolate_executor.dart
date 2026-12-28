import 'dart:async';
import 'dart:collection';
import 'dart:core';
import 'dart:isolate';

import 'ipc_isolate_common.dart';
import 'ipc_isolate_worker.dart';
import '../pipe/ipc_message.dart';

// ----------------------------------------------------------------------------

/// Handle to worker task on parent isolate side.  The handle provides access to
/// the result, send messages to child isolate, retrieve current progress, start
/// and end times (if available), and cancelled or error states.
abstract interface class IpcTaskHandle {
  /// Globally unique task id for child task
  int get id;

  /// User-defined name of task, or name of method
  String? get name;

  /// Handle to the result object
  Future<IpcIsolateResult> get result;

  /// Function to instruct child task to cancel it's actions
  void Function() get cancel;

  /// Function to send a message to child task
  void Function(IpcMessage msg) get send;

  /// Current progress (0.0 - 1.0)
  double? get progress;

  /// Start time of task.  If task is still in queue or cancelled, start time will be null
  DateTime? get startTime;

  /// End time of task.  If task is still pending, end time will be null
  DateTime? get endTime;

  /// Whether task has been cancelled by parent or child
  bool get isCancelled;

  /// Whether task encountered an error/exception
  bool get isErrored;
}

/// [_IpcInternalTaskHandle] is the handle to the isolate worker process spawned, and holds the result, as well as
/// methods to send messages to the worker isolate, and cancel the worker isolate
class _IpcInternalTaskHandle implements IpcTaskHandle {
  _IpcInternalTaskHandle({
    required this.id,
    required this.name,
    required this.cancel,
    required this.send,
  });

  @override
  final int id;

  @override
  final String? name;

  @override
  DateTime? get startTime => _startTime;

  @override
  DateTime? get endTime => _endTime;

  /// [result] from the worker isolate
  @override
  Future<IpcIsolateResult> get result => _completer.future;

  /// Method to request worker isolate to cancel it's activities
  /// Returns true, if message to cancel task was sent,
  /// else false if task is no longer valid (ie. cancelled or finished)
  @override
  final bool Function() cancel;

  /// Method to send messages to the worker isolate
  /// Returns true, if message to cancel task was sent,
  /// else false if task is no longer valid (ie. cancelled or finished)
  @override
  final bool Function(IpcMessage msg) send;

  /// Indicates whether task was cancelled
  @override
  bool get isCancelled => _isCancelled;

  /// Indicates whether task errored out
  @override
  bool get isErrored => _isErrored;

  DateTime? _startTime;
  DateTime? _endTime;

  bool _isCancelled = false;
  bool _isErrored = false;

  /// Progress indicator of task (usually a value between 0.0 and 1.0)
  @override
  double? progress;

  /// completer for task
  final Completer<IpcIsolateResult> _completer = Completer<IpcIsolateResult>();
}

class _IpcCallerTaskEntry {
  _IpcCallerTaskEntry({required this.detail, required this.handle});

  final IpcTaskDetail detail;
  final _IpcInternalTaskHandle handle;
  bool isCancelled = false;
  bool isFinished = false;
}

/// [IpcIsolateExecutor] is used to invoke a worker isolate, and have it perform a desired task.
///
/// Multiple tasks may be queued up, if [keepAlive] flag is set when creating the executor.  This allows
/// the child isolate managed by the executor to be reused to execute multiple tasks sequentially.
class IpcIsolateExecutor {
  /// Create an processing agent that will manage the life cycle of an isolate.
  /// [keepAlive] determines whether the isolate created by this class is re-usable
  /// to run multiple tasks, or if will handle only a single task and termine.
  IpcIsolateExecutor({this.keepAlive = false});

  /// Internal queue of tasks w/ details registered by user
  final Queue<IpcTaskDetail> _taskQueue = Queue<IpcTaskDetail>();

  /// Current running or active task
  IpcTaskHandle? _activeTaskHandle;

  /// Is [IpcIsolateExecutor] currently processing a task
  bool get active => _activeTaskHandle != null;

  /// Task details of currently running task
  IpcTaskDetail? get activeTaskDetail => _activeTaskHandle != null
      ? _taskMap[_activeTaskHandle!.id]?.detail
      : null;

  /// Task handle of currently running task
  IpcTaskHandle? get activeTaskHandle => _activeTaskHandle;

  /// Internal map of tasks
  final Map<int, _IpcCallerTaskEntry> _taskMap = {};

  /// Get handle to task by its id.
  IpcTaskHandle? getTaskHandle(int taskId) => _taskMap[taskId]?.handle;

  /// Get details of task by its id.
  IpcTaskDetail? getTaskDetail(int taskId) => _taskMap[taskId]?.detail;

  /// Check if task id is valid, or belongs to a task in this [IpcIsolateExecutor] instance.
  bool isTask(int taskId) => (_taskMap[taskId] != null);

  /// Check if task was cancelled
  bool isTaskCancelled(int taskId) => (_taskMap[taskId]?.isCancelled) ?? false;

  /// Check if task has finished
  bool isTaskFinished(int taskId) => (_taskMap[taskId]?.isFinished) ?? false;

  /// Cancel a task (whether active or in pending queue)
  void cancelTask(int taskId) {
    _IpcCallerTaskEntry? entry = _taskMap[taskId];
    if (entry != null) {
      entry.isCancelled = true;
      _sendMessage(['cancel', taskId]);
    }
  }

  /// [keepAlive] indicates whether the isolate controlled by this [IpcIsolateExecutor] is re-usable
  /// to run other tasks, sequentially or not.
  final bool keepAlive;

  // ----------------------------------------------------------------------------
  // Client/Flutter/UI-side code
  // ----------------------------------------------------------------------------

  final ReceivePort _receivePort = ReceivePort();
  SendPort? _sendPort;

  /// state of executor
  bool _started = false;
  bool _finished = false;

  /// loss-less messaging to child isolate
  final List<Object?> _sendPendingQueue = [];
  void _sendMessage(Object? message) {
    if (_sendPort != null) {
      _sendPort!.send(message);
    } else {
      _sendPendingQueue.add(message);
    }
  }

  void _setSendPort(SendPort sendPort) {
    _sendPort = sendPort;
    if (_sendPendingQueue.isNotEmpty) {
      for (int i = 0; i < _sendPendingQueue.length; i++) {
        _sendPort!.send(_sendPendingQueue[i]);
      }
      _sendPendingQueue.clear();
    }
  }

  /// cleanup routine
  void _cleanup() {
    _finished = true;
    _sendMessage(['terminate']);
    _sendPendingQueue.clear();
    _receivePort.close();
  }

  /// Cleanup resources and dispose
  void dispose() {
    _cleanup();
  }

  /// Executor has been disposed or terminated.  It can no longer start additional tasks.
  bool get isDisposed => _finished;

  /// [start] creates an isolate and assigns a task to the isolate.  If the isolate was
  /// already created, it adds the tasks the queue, so it may run after the prior task
  /// completes.
  Future<IpcTaskHandle> start({required IpcTaskDetail task}) async {
    if (_finished) {
      throw IpcException(
        'IpcIsolateExecutor instance is no longer valid or had terminated.',
      );
    }

    IpcTaskInfo taskInfo = IpcTaskInfo(
      id: task.id,
      name: task.name,
      method: task.method,
      args: task.args,
    );
    _IpcInternalTaskHandle taskHandle = _IpcInternalTaskHandle(
      id: task.id,
      name: task.name,
      cancel: () {
        if (_finished ||
            isTaskCancelled(taskInfo.id) ||
            isTaskFinished(taskInfo.id)) {
          return false;
        }
        _taskMap[taskInfo.id]?.isCancelled = true;
        _sendMessage(['cancel', task.id]);
        return true;
      },
      send: (IpcMessage msg) {
        if (_finished ||
            isTaskCancelled(taskInfo.id) ||
            isTaskFinished(taskInfo.id)) {
          return false;
        }
        _sendMessage(['message', task.id, msg]);
        return true;
      },
    );

    if (!_started) {
      _started = true;
      // Listen for background isolate messages.
      _receivePort.listen(_portOnData);
      if (task.isMethodValid) _taskQueue.add(task);

      try {
        // add pending task to map
        _taskMap[taskInfo.id] = _IpcCallerTaskEntry(
          detail: task,
          handle: taskHandle,
        );
        // spawn isolate w/ task information
        await Isolate.spawn(ipcIsolateWorkerRouter, [
          _receivePort.sendPort,
          keepAlive,
          taskInfo,
        ], onExit: _receivePort.sendPort);
      } catch (e) {
        _cleanup();
        rethrow;
      }
    } else {
      // add pending task to map
      _taskMap[taskInfo.id] = _IpcCallerTaskEntry(
        detail: task,
        handle: taskHandle,
      );
      // send new task to isolate to queue up or execute (if idle)
      _sendMessage(['task', taskInfo]);
    }
    // return task handle to caller
    return taskHandle;
  }

  void _portOnData(dynamic message) {
    if (message == null) {
      // Isolate exited unexpectedly or after completion.
      for (MapEntry<int, _IpcCallerTaskEntry> entry in _taskMap.entries) {
        if (!entry.value.handle._completer.isCompleted) {
          entry.value.handle._completer.completeError(
            IpcException('Background isolate terminated unexpectedly'),
          );
        }
      }
      _cleanup();
      return;
    }

    final data = message as List;
    switch (data[0]) {
      case 'commPort':
        {
          // receives: <SendPort>
          _setSendPort(data[1] as SendPort);
          // Handle cancellation requested before worker initialization.
          if (!_finished) {
            for (MapEntry<int, _IpcCallerTaskEntry> entry in _taskMap.entries) {
              if (isTaskCancelled(entry.key)) {
                _sendMessage(['cancel', entry.key]);
              }
            }
          }
          break;
        }
      case 'progress':
        {
          // receives: <taskId> , <Progress>, <Activity>, <Detail>, <UserData>
          if (!_finished) {
            try {
              int id = data[1] as int;
              double? progress = data[2] as double;
              String? activity = data[3] as String;
              String? detail = data[4] as String;
              dynamic userdata = data[5] as dynamic;
              _IpcCallerTaskEntry? taskEntry = _taskMap[id];
              if (taskEntry != null) {
                taskEntry.handle.progress = progress;
                taskEntry.detail.onProgress?.call(
                  progress,
                  activity,
                  detail,
                  userdata,
                );
              }
            } catch (_) {
              // A UI callback exception should not terminate processing.
            }
          }
          break;
        }
      case 'message':
        {
          // receives: <taskId> , <IpcMessage>
          if (!_finished) {
            try {
              int id = data[1] as int;
              IpcMessage? msg = data[2] as IpcMessage?;
              if (msg != null) {
                _IpcCallerTaskEntry? taskEntry = _taskMap[id];
                if (taskEntry != null) {
                  taskEntry.detail.onMessage?.call(msg);
                }
              }
            } catch (_) {
              //
            }
          }
          break;
        }
      case 'result':
        {
          // receives: <taskId> , <IpcIsolateResult>
          int id = data[1] as int;
          _IpcCallerTaskEntry? taskEntry = _taskMap[id];
          if (taskEntry != null) {
            if (!taskEntry.handle._completer.isCompleted) {
              IpcIsolateResult result = data[2] as IpcIsolateResult;
              taskEntry.handle._endTime = result.timestamp;
              taskEntry.handle._completer.complete(result);
            }
          }
          break;
        }
      case 'cancelled':
        {
          // receives: <taskId>
          int id = data[1] as int;
          _IpcCallerTaskEntry? taskEntry = _taskMap[id];
          if (taskEntry != null) {
            if (!taskEntry.handle._completer.isCompleted) {
              taskEntry.isCancelled = true;
              taskEntry.handle._isCancelled = true;
              taskEntry.handle._completer.completeError(
                IpcIsolateCancelledException(),
              );
            }
          }
          break;
        }
      case 'error':
        {
          // receives: <taskId> , <exception message>
          int id = data[1] as int;
          _IpcCallerTaskEntry? taskEntry = _taskMap[id];
          if (taskEntry != null) {
            if (!taskEntry.handle._completer.isCompleted) {
              taskEntry.isCancelled = true;
              taskEntry.handle._isErrored = true;
              taskEntry.handle._completer.completeError(
                Exception(data[2] as String),
              );
            }
          }
          break;
        }
      case 'started':
        {
          // receives: <taskId>, <DateTime timestamp>, <# of pending tasks in isolate's queue>
          int id = data[1] as int;
          _IpcCallerTaskEntry? taskEntry = _taskMap[id];
          if (taskEntry != null) {
            _activeTaskHandle = taskEntry.handle;
            taskEntry.handle._startTime = data[2] as DateTime;
            try {
              taskEntry.detail.onStart?.call();
            } catch (_) {}
          }
          break;
        }
      case 'ended':
        {
          // receives: <taskId> , <DateTime timestamp>, <# of pending tasks in isolate's queue>
          int id = data[1] as int;
          _IpcCallerTaskEntry? taskEntry = _taskMap[id];
          if (taskEntry != null) {
            taskEntry.isFinished = true;
            taskEntry.handle._endTime = data[2] as DateTime;
            try {
              taskEntry.detail.onFinish?.call();
            } catch (_) {}
            // if task ended without a result, error, or cancellation, return IpcIsolateResult w/ nulls
            if (!taskEntry.handle._completer.isCompleted) {
              taskEntry.handle._completer.complete(
                IpcIsolateResult(rc: null, status: null, data: null),
              );
            }
            // remove task from queue & map
            _removeTaskFromQueue(id);
            _activeTaskHandle = null;
          }
          if (!keepAlive) _cleanup();
          break;
        }
    }
  }

  /// Remove task from task queue.  The task has completed and terminated
  void _removeTaskFromQueue(int taskId) {
    // remove task from queue
    for (int i = 0; i < _taskQueue.length; i++) {
      IpcTaskDetail detail = _taskQueue.elementAt(i);
      if (detail.id == taskId) {
        _taskQueue.remove(detail);
        break;
      }
    }
    // remove task from map
    _taskMap.remove(taskId);
  }
}
