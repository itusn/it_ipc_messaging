import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:it_ipc_messaging/it_ipc_messaging.dart';

/*
 To run test:

 > flutter test
    OR
 > flutter test test/busy_test.dart

 */

void debugPrint(String text) {
  if (kDebugMode) print(text);
}

void main() {
  testBusyIndicator();
  testBusyException();
}

void testBusyIndicator() {
  test('BusyIndicator #1', () async {

    // declare busy indicator
    BusyIndicator busyIndicator = BusyIndicator(
      name: 'test',
      onEnter: () {
        // do refresh UI or something as necessary
      },
      onExit: () {
        // do refresh UI or something as necessary
      }
    );
    
    busyIndicator.enter();
    busyIndicator.enter(userData: "green" );
    busyIndicator.enter();
    busyIndicator.enter(userData: "yellow" );
    busyIndicator.enter();
    busyIndicator.enter(userData: "red" );

    debugPrint("Application is busy: ${busyIndicator.isBusy}");
    expect(busyIndicator.isBusy, equals(true));

    debugPrint("${busyIndicator} w/ user data: ${busyIndicator.userData}");
    expect(busyIndicator.userData, equals("red"));

    busyIndicator.exit();
    expect(busyIndicator.isBusy, equals(true));

    debugPrint("${busyIndicator} w/ user data: ${busyIndicator.userData}");
    expect(busyIndicator.userData, equals("yellow"));

    WaitUtility.waitForCondition((_,_) {
      if (busyIndicator.isBusy) {
        busyIndicator.exit();
        debugPrint("${busyIndicator} w/ user data: ${busyIndicator.userData}");
        return !busyIndicator.isBusy;
      } else {
        return true;
      }
    });

    await busyIndicator.wait();
    debugPrint("Application is busy: ${busyIndicator.isBusy}");
    expect(busyIndicator.isBusy, equals(false));

    busyIndicator.dispose();
    
  });
}

void testBusyException() {
  test('BusyException #1', () async {
    BusyIndicator applicationActivity = BusyIndicator();
    try {
      // Best practice: Enclose application activity around try - finally
      try {
        applicationActivity.enter();
        expect(applicationActivity.isBusy, equals(true));

        debugPrint("Q: Is application doing activity?");
        debugPrint("A: ${applicationActivity.isBusy? 'Yes' : 'No' }");

        throw Exception('Yikes!  Something bad happened!');

      } finally {
        applicationActivity.exit();
      }

    } catch (_) {
      // ignore
    }

    debugPrint("Q: How about now?");
    debugPrint("A: ${applicationActivity.isBusy? 'Yes' : 'No' }");
    expect(applicationActivity.isBusy, equals(false));

    // dispose application activity
    applicationActivity.dispose();

    // wait should immediately return, since busy indicator was disposed
    await applicationActivity.wait();

  });
}