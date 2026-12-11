import 'dart:async';

import 'package:flutter/foundation.dart';

import 'activity.dart';

/// §03's Activity Stack: every registered activity lives here, ordered by
/// priority then recency. The Island only ever renders [top] — everything
/// below is suspended, not destroyed, so restoring it later never recreates
/// it (a suspended activity is a live value sitting lower in the list).
class ActivityStack extends ChangeNotifier {
  ActivityStack({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final List<Activity> _entries = [];
  final Map<String, _Countdown> _countdowns = {};

  Activity? get top => _entries.isEmpty ? null : _entries.first;

  List<Activity> get entries => List.unmodifiable(_entries);

  /// When the activity on top will age out on its own, or null if it has no
  /// timer (or is not on top, where its clock is paused; see [register]).
  DateTime? deadlineOf(String id) {
    final countdown = _countdowns[id];
    if (countdown == null || !countdown.running) return null;
    return countdown.startedAt!.add(countdown.remaining);
  }

  /// How long [id] still has to show, whether its clock is running or paused.
  Duration? remainingOf(String id) {
    final countdown = _countdowns[id];
    if (countdown == null) return null;
    if (!countdown.running) return countdown.remaining;
    final left = countdown.remaining - _now().difference(countdown.startedAt!);
    return left.isNegative ? Duration.zero : left;
  }

  /// Inserts at the position its priority earns. Ties go to the new entry —
  /// "most-recently-registered wins the top slot" is the only tiebreaker
  /// that needs no cross-provider negotiation.
  ///
  /// If an activity with the same id is already registered, this instead
  /// replaces it in place: a provider pushing a fresh value for an activity
  /// that already exists (a battery percentage ticking down, say) is an
  /// update, not a new arrival, and shouldn't jump the queue every time it
  /// happens to refresh.
  ///
  /// A timed activity (`autoDismissAfter`) only spends its time while it is on
  /// top. If something more important is already showing, it waits its turn
  /// with its full time ahead of it; if something more important arrives while
  /// it is showing, its clock stops and picks up again with whatever was left
  /// when it is on top once more. Registering it again always starts its time
  /// over.
  void register(Activity activity) {
    _countdowns.remove(activity.id)?.cancel();
    final duration = activity.autoDismissAfter;
    if (duration != null) _countdowns[activity.id] = _Countdown(duration);

    final existingIndex = _entries.indexWhere((existing) => existing.id == activity.id);
    if (existingIndex != -1) {
      _entries[existingIndex] = activity;
    } else {
      final insertIndex = _entries.indexWhere((existing) => existing.priority.index >= activity.priority.index);
      if (insertIndex == -1) {
        _entries.add(activity);
      } else {
        _entries.insert(insertIndex, activity);
      }
    }
    _syncCountdowns();
    notifyListeners();
  }

  /// Completion, expiration, or dismissal — all pop the same way. Whatever
  /// is now on top (if anything) resumes rendering from its retained state.
  void remove(String id) {
    _countdowns.remove(id)?.cancel();
    final removed = _entries.any((e) => e.id == id);
    _entries.removeWhere((e) => e.id == id);
    if (removed) {
      _syncCountdowns();
      notifyListeners();
    }
  }

  /// Runs the clock of whatever is on top and pauses every other one, keeping
  /// what each has left.
  void _syncCountdowns() {
    final topId = top?.id;
    for (final entry in _countdowns.entries.toList()) {
      final countdown = entry.value;
      if (entry.key == topId) {
        if (!countdown.running) countdown.start(_now(), () => remove(entry.key));
      } else if (countdown.running) {
        countdown.pause(_now());
      }
    }
  }

  @override
  void dispose() {
    for (final countdown in _countdowns.values) {
      countdown.cancel();
    }
    _countdowns.clear();
    super.dispose();
  }
}

/// One activity's time on the surface: running while it is on top, paused with
/// what is left otherwise.
class _Countdown {
  _Countdown(this.remaining);

  Duration remaining;
  DateTime? startedAt;
  Timer? _timer;

  bool get running => _timer != null;

  void start(DateTime now, void Function() onDone) {
    startedAt = now;
    _timer = Timer(remaining, onDone);
  }

  void pause(DateTime now) {
    final left = remaining - now.difference(startedAt!);
    remaining = left.isNegative ? Duration.zero : left;
    cancel();
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    startedAt = null;
  }
}
