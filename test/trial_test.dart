import 'package:flutter_test/flutter_test.dart';
import 'package:shaqaale/data/cloud.dart';

void main() {
  test('parses the server Date header', () {
    expect(parseHttpDate('Tue, 22 Dec 2026 10:15:30 GMT'),
        DateTime.utc(2026, 12, 22, 10, 15, 30).millisecondsSinceEpoch);
  });

  Cloud trial({required int startedDaysAgo, int serverAhead = 0}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return Cloud()
      ..on = true
      ..email = 'boss@example.com'
      ..wsRegistered = true
      ..wsApproved = false
      ..wsCreated = now - startedDaysAgo * Duration.millisecondsPerDay
      ..serverNow = now + serverAhead * Duration.millisecondsPerDay;
  }

  test('new company gets 30 days and is not blocked', () {
    final c = trial(startedDaysAgo: 0);
    expect(c.trialDaysLeft, 30);
    expect(c.appBlocked, isFalse);
  });

  test('day 29 still open, day 30 blocked', () {
    expect(trial(startedDaysAgo: 29).appBlocked, isFalse);
    expect(trial(startedDaysAgo: 30).appBlocked, isTrue);
  });

  test('winding the device clock back does not reopen it', () {
    // Device clock says day 10, but the server was last seen at day 31.
    expect(trial(startedDaysAgo: 10, serverAhead: 21).appBlocked, isTrue);
  });

  test('approved company is never blocked', () {
    final c = trial(startedDaysAgo: 400)..wsApproved = true;
    expect(c.appBlocked, isFalse);
  });

  test('unknown start (old cache) is not blocked', () {
    final c = trial(startedDaysAgo: 0)..wsCreated = 0;
    expect(c.appBlocked, isFalse);
  });
}
