import 'dart:async';

/// Busy Indicator is a utility class that is used to check whether
/// an application is busy processing some activity or is idle.
///
/// enter() is called by the application when it is performing some activity.  exit()
/// is called when the application completes the activity.  If multiple activities
/// are initiated with different durations, Busy indicator will be able to track
/// whether some activity is currently being performed.  The utility class may
/// be used to also wait til activities are completed before performing an action.
class BusyIndicator {
  /// Name of busy counter (informational only)
  final String? name;

  /// callback when busy state is entered
  dynamic Function()? _onEnter;

  /// callback when busy state is exited
  dynamic Function()? _onExit;

  /// Constructor for busy indicator.
  /// [name] is an optional name of the indicator for informational purposes only.
  /// [onEnter] callback called every time enter() method is invoked.
  /// [onExit] callback called every time exit() method is invoked.
  ///
  /// Example:
  /// ```dart
  /// late BusyIndicator _busyIndicator = BusyIndicator(
  ///   name: 'Activity'
  ///   // refresh user interface on entering an activity
  ///   onEnter: () { if (mounted) setState(() { }); }
  ///   // refresh user interface on exiting an activity
  ///   onExit: () { if (mounted) setState(() { }); }
  /// );
  /// ```
  BusyIndicator({
    this.name,
    dynamic Function()? onEnter,
    dynamic Function()? onExit,
  }) {
    _onEnter = onEnter;
    _onExit = onExit;
  }

  /// A busy counter that measures the # of times enter() was called.
  /// Alternatively, it is the # of concurrent activities being performed.
  int _busyCounter = 0;

  /// A list user-defined data w/
  final List<_BusyUserData> _busyUserDataList = [];

  /// Enter into busy state (increment counter)
  /// [userData] an optional user-defined data object that is available while
  /// busy counter is equal to or greater than current activity level
  /// Example:
  /// ```dart
  /// _busyIndicator.enter(userData: Colors.yellow);
  /// // A call to _busyIndicator.userdata returns Colors.yellow
  /// _busyIndicator.enter();
  /// // A call to _busyIndicator.userdata returns Colors.yellow
  /// _busyIndicator.enter(userData: Colors.red);
  /// // A call to _busyIndicator.userdata returns Colors.red
  /// _busyIndicator.exit();
  /// // A call to _busyIndicator.userdata returns Colors.yellow
  /// ```
  void enter({dynamic userData}) {
    if (_isDisposed) return;
    _busyCounter++;
    if (userData != null) {
      _busyUserDataList.add(
        _BusyUserData(userdata: userData, counter: _busyCounter),
      );
    }
    try {
      _onEnter?.call();
    } catch (_) {
      // ignore any exceptions thrown by callback
    }
  }

  /// exit busy state (decrement busy counter).  Removes any busy userdata
  /// intended for higher busy counter value.
  void exit() {
    if (_isDisposed || _busyCounter <= 0) return;
    _busyCounter--;
    while (_busyUserDataList.isNotEmpty &&
        (_busyUserDataList.last.counter > _busyCounter)) {
      _busyUserDataList.removeLast();
    }
    try {
      _onExit?.call();
    } catch (_) {
      // ignore any exceptions thrown by callback
    }
    // check if there is a pending 0-condition completer
    if (_busyCounter == 0 && _completer != null) {
      _completer!.complete();
      _completer = null;
    }
  }

  /// wait for busy counter to get to a specific value (or below).
  /// If counter = 0, it uses a completer to wait
  /// If counter > 0, it uses a completer w/ polling to check if condition is met
  /// Example:
  /// ```dart
  /// _busyIndicator.wait(); // waits til all activities/tasks have exited.
  /// _busyIndicator.wait(counter: 3); // wait til there are only 3 background activities/tasks being performed.
  /// ```
  Future<void> wait({
    int counter = 0,
    Duration pollingInterval = const Duration(milliseconds: 20),
    bool forcePolling = false,
  }) async {
    if (_isDisposed) return;
    if (_busyCounter <= counter) return;
    if (counter != 0 || forcePolling) {
      // waiting on non-zero counter
      var completer = Completer<void>();
      Timer.periodic(pollingInterval, (timer) async {
        if (_busyCounter <= counter || _isDisposed) {
          // abort completed, cancel timer
          timer.cancel();
          completer.complete();
        }
      });
      await completer.future;
    } else {
      // wait for busy counter to go to zero.  Triggered by an exit() call & busy counter = 0 condition.
      _completer = Completer<void>();
      await _completer?.future;
    }
  }

  /// return true if not disposed
  bool get active => !_isDisposed;

  /// return true if busy (ie. counter > 0).  Number of concurrent activities is not zero.
  /// If the BusyIndicator instance was disposed, it will return false.
  bool get isBusy => (_busyCounter != 0 && !_isDisposed);

  /// return depth of busy (ie. how many times busy state was entered... counter value).
  int get busyCounter => _busyCounter;

  /// return current user data value based on busy counter.
  dynamic get userData =>
      (_busyUserDataList.isNotEmpty ? _busyUserDataList.last.userdata : null);

  /// Is [BusyIndicator] disposed
  bool _isDisposed = false;

  /// Completer for counter=0 condition
  Completer<void>? _completer;

  /// Frees up all wait operations, and reset counter to 0.  Once disposed it called,
  /// the instance may not be used (ie. enter(), exit(), and wait() operations will return
  /// immediately without performing any action.
  void dispose() {
    // free completer
    _completer?.complete();
    _completer = null;
    // set flag and reset counter
    _isDisposed = true;
    _busyCounter = 0;
  }

  /// String representation of busy indicator
  @override
  String toString() {
    return "{BusyIndicator ${name ?? "(unnamed)"}: counter: $_busyCounter}";
  }
}

/// Container to hold user-defined data, and the # of times busy state was entered.
class _BusyUserData {
  _BusyUserData({required this.userdata, required this.counter});
  final dynamic userdata;
  final int counter;
}
