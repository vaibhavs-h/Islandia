/// When the in-progress download card is on screen — pulled out of
/// island_shell.dart as a pure function so the rules are unit-testable.
///
/// - Nothing transferring: nothing shown.
/// - Music (Now Playing) active: the card shows for a short window when a
///   transfer *starts*, then steps aside for Now Playing even though the
///   download carries on. It comes back for another window when a *new*
///   transfer starts. (The shell restarts the window whenever the user
///   opens or presses something on the card.)
/// - Music not active: the card stays for as long as anything transfers.
class DownloadPresentationDecision {
  const DownloadPresentationDecision({
    required this.show,
    required this.restartTimer,
    required this.cancelTimer,
    required this.suppressed,
  });

  /// Whether the progress activity should be registered.
  final bool show;

  /// (Re)start the "step aside for Now Playing" timer.
  final bool restartTimer;

  /// Stop that timer — it only applies while music is active.
  final bool cancelTimer;

  /// The card has already had its window while music was active and is
  /// staying hidden until a new transfer starts or music stops.
  final bool suppressed;
}

DownloadPresentationDecision decideDownloadPresentation({
  required bool hasTransfers,
  required bool nowPlayingActive,
  required bool hasNewTransfer,
  required bool suppressed,
  required bool timerRunning,
}) {
  if (!hasTransfers) {
    return const DownloadPresentationDecision(show: false, restartTimer: false, cancelTimer: true, suppressed: false);
  }
  if (!nowPlayingActive) {
    return const DownloadPresentationDecision(show: true, restartTimer: false, cancelTimer: true, suppressed: false);
  }
  final stillSuppressed = hasNewTransfer ? false : suppressed;
  if (stillSuppressed) {
    return const DownloadPresentationDecision(show: false, restartTimer: false, cancelTimer: false, suppressed: true);
  }
  return DownloadPresentationDecision(
    show: true,
    restartTimer: hasNewTransfer || !timerRunning,
    cancelTimer: false,
    suppressed: false,
  );
}
