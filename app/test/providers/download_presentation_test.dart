import 'package:flutter_test/flutter_test.dart';
import 'package:islandia/providers/download_presentation.dart';

DownloadPresentationDecision decide({
  bool hasTransfers = true,
  bool nowPlayingActive = false,
  bool hasNew = false,
  bool suppressed = false,
  bool timerRunning = false,
}) {
  return decideDownloadPresentation(
    hasTransfers: hasTransfers,
    nowPlayingActive: nowPlayingActive,
    hasNewTransfer: hasNew,
    suppressed: suppressed,
    timerRunning: timerRunning,
  );
}

void main() {
  test('nothing transferring: hidden, timer cancelled, suppression cleared', () {
    final d = decide(hasTransfers: false, nowPlayingActive: true, suppressed: true, timerRunning: true);
    expect((d.show, d.cancelTimer, d.restartTimer, d.suppressed), (false, true, false, false));
  });

  test('music NOT active: shown for as long as it runs, no timer', () {
    final d = decide(nowPlayingActive: false, hasNew: true, timerRunning: true, suppressed: true);
    expect((d.show, d.cancelTimer, d.restartTimer, d.suppressed), (true, true, false, false));
  });

  test('music active, a transfer just started: shown and the 5s window starts', () {
    final d = decide(nowPlayingActive: true, hasNew: true);
    expect((d.show, d.restartTimer, d.suppressed), (true, true, false));
  });

  test('music active, progress updates mid-window: stays shown, window is NOT restarted', () {
    final d = decide(nowPlayingActive: true, timerRunning: true);
    expect((d.show, d.restartTimer), (true, false));
  });

  test('music active, window already used up: stays hidden despite progress updates', () {
    final d = decide(nowPlayingActive: true, suppressed: true);
    expect((d.show, d.restartTimer, d.suppressed), (false, false, true));
  });

  test('music active, window used up, then a NEW transfer starts: shown again with a fresh window', () {
    final d = decide(nowPlayingActive: true, suppressed: true, hasNew: true);
    expect((d.show, d.restartTimer, d.suppressed), (true, true, false));
  });

  test('music starts while a persistent card is showing: it gets a window, then steps aside', () {
    final d = decide(nowPlayingActive: true, timerRunning: false);
    expect((d.show, d.restartTimer), (true, true));
  });

  test('music stops while the card was suppressed: it comes back and stays', () {
    final d = decide(nowPlayingActive: false, suppressed: true);
    expect((d.show, d.suppressed), (true, false));
  });
}
