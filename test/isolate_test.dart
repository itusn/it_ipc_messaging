import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:it_ipc_messaging/it_ipc_messaging.dart';

/*
 To run test:

 > flutter test
    OR
 > flutter test test/isolate_test.dart

 */

void debugPrint(String text) {
  if (kDebugMode) print(text);
}

void main() {
  testSimpleIsolate();
  testNamedIsolate();
  testKeepAliveIsolate();
}

// -----------------------------------------------------------------------------
// Isolate Method: calculator
Future<void> calculator(IpcIsolateWorker worker) async {
  switch (worker.task.args[0]) {
    case "add":
      {
        worker.sendResult(
          IpcIsolateResult(
            rc: 0,
            status: "ok",
            data: worker.task.args[1] + worker.task.args[2],
          ),
        );
        break;
      }
    case "subtract":
      {
        worker.sendResult(
          IpcIsolateResult(
            rc: 0,
            status: "ok",
            data: worker.task.args[1] - worker.task.args[2],
          ),
        );
        break;
      }
    case "wadd":
      {
        worker.sendProgress(0.0, "Calculator", "Preparing");
        // wait for random duration
        await WaitUtility.waitForCondition(
          (Duration elapsedTime, double elaspedPercentage) {
            worker.sendProgress(
              elaspedPercentage,
              "Calculator",
              "Processing ${worker.task.args[0]}",
            );
            return false;
          },
          interval: Duration(milliseconds: 200),
          timeout: WaitUtility.randomDuration(
            duration1: Duration(milliseconds: 500),
            duration2: Duration(milliseconds: 2000),
          ),
        );
        worker.sendProgress(1.0, "Calculator", "Done");
        // return result
        worker.sendResult(
          IpcIsolateResult(
            rc: 0,
            status: "ok",
            data: worker.task.args[1] + worker.task.args[2],
          ),
        );
        break;
      }
    case "wsubtract":
      {
        worker.sendProgress(0.0, "Calculator", "Preparing");
        // wait for random duration
        await WaitUtility.waitForCondition(
          (Duration elapsedTime, double elaspedPercentage) {
            worker.sendProgress(
              elaspedPercentage,
              "Calculator",
              "Processing ${worker.task.args[0]}",
            );
            return false;
          },
          interval: Duration(milliseconds: 200),
          timeout: WaitUtility.randomDuration(
            duration1: Duration(milliseconds: 500),
            duration2: Duration(milliseconds: 2000),
          ),
        );
        worker.sendProgress(1.0, "Calculator", "Done");
        // return result
        worker.sendResult(
          IpcIsolateResult(
            rc: 0,
            status: "ok",
            data: worker.task.args[1] - worker.task.args[2],
          ),
        );
        break;
      }
    default:
      {
        worker.sendError("Invalid request");
      }
  }
}

// -----------------------------------------------------------------------------
void testSimpleIsolate() {
  test('Isolate Basic #1', () async {
    IpcTaskHandle handle = await IpcIsolateExecutor().start(
      task: IpcTaskDetail(
        name: "Test",
        method: calculator,
        args: ["add", 10, 20],
      ),
    );

    IpcIsolateResult result = await handle.result;

    expect(result.rc, equals(0));
    expect(result.status, equals("ok"));
    expect(result.data, equals(30));
    debugPrint("Result is ${result.data}");
  });
}

void testNamedIsolate() {
  test('Isolate Named #1', () async {
    // register isolate function w/ Ipc Registry
    ipcIsolateTaskRegistry.register("my calculator", calculator);

    // track busy state of calculator
    BusyIndicator calculatorActivity = BusyIndicator(
      onEnter: () {
        debugPrint("Background calculator process started.");
      },
      onExit: () {
        debugPrint("Background calculator process finished.");
      },
    );

    IpcIsolateExecutor executor = IpcIsolateExecutor();
    IpcTaskHandle handle = await executor.start(
      task: IpcTaskDetail(
        name: "my calculator",
        args: ["subtract", 50, 30],
        onStart: () {
          calculatorActivity.enter();
        },
        onFinish: () {
          calculatorActivity.exit();
        },
      ),
    );

    IpcIsolateResult result = await handle.result;

    expect(result.rc, equals(0));
    expect(result.status, equals("ok"));
    expect(result.data, equals(20));
    debugPrint("Result is ${result.data}");
    debugPrint("Start time: ${handle.startTime}");
    debugPrint("End time: ${handle.endTime}");

    // wait till calculator processor has completed
    await calculatorActivity.wait();

    executor.dispose();
  });
}

void testKeepAliveIsolate() {
  test('Isolate Keep Alive #1', () async {
    // register isolate function w/ Ipc Registry
    ipcIsolateTaskRegistry.register("calculator", calculator);

    // track busy state of calculator
    BusyIndicator calculatorActivity = BusyIndicator(
      onEnter: () {
        debugPrint("Background calculator process started.");
      },
      onExit: () {
        debugPrint("Background calculator process finished.");
      },
    );

    IpcIsolateExecutor executor = IpcIsolateExecutor(keepAlive: true);

    Random rand = Random(DateTime.now().millisecondsSinceEpoch);
    List<String> calculatorOperations = ["wadd", "wsubtract"];
    for (int i = 0; i < 5; i++) {
      String operation = calculatorOperations.elementAt(
        rand.nextInt(calculatorOperations.length),
      );
      int num1 = rand.nextInt(100);
      int num2 = rand.nextInt(100);

      IpcTaskHandle handle = await executor.start(
        task: IpcTaskDetail(
          name: "calculator",
          args: [operation, num1, num2],
          onProgress: (percentage, activity, detail, data) {
            debugPrint(
              "Caculator performing $activity. $detail (at ${((percentage ?? 0) * 100).toInt()}%)",
            );
          },
          onStart: () {
            calculatorActivity.enter();
          },
          onFinish: () {
            calculatorActivity.exit();
          },
        ),
      );

      IpcIsolateResult result = await handle.result;

      expect(result.rc, equals(0));
      expect(result.status, equals("ok"));
      switch (operation) {
        case "wadd":
          {
            expect(result.data, equals(num1 + num2));
            break;
          }
        case "wsubtract":
          {
            expect(result.data, equals(num1 - num2));
            break;
          }
      }
      debugPrint("Result is ${result.data}");
      debugPrint("Start time: ${handle.startTime}");
      debugPrint("End time: ${handle.endTime}");

      // wait till calculator processor has completed
      await calculatorActivity.wait();
    }

    executor.dispose();
  });
}
