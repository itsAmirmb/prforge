import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/feedback/feedback_service.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/rest_countdown.dart';
import 'rest_timer_state.dart';

/// Makes the rest-over beep and the spoken next set work with the screen off.
///
/// While the app is in the foreground the Dart timer in RestTimerBar does the
/// job. When the app goes to the background Dart timers can stop (Android may
/// freeze a cached app), so two things happen:
/// - The end time is handed to the OS (an exact alarm) for the beep, vibration
///   and notification.
/// - A foreground service with a wake lock keeps the process alive, so the Dart
///   timer still fires and speaks the next set.
/// [takeArmed] lets the foreground timer know the OS already played the beep,
/// so it is not played twice.
class RestAlarmController with WidgetsBindingObserver {
  RestAlarmController(this._ref)
      : _feedback = _ref.read(feedbackServiceProvider) {
    WidgetsBinding.instance.addObserver(this);
    _ref.listen<RestTimerState?>(restTimerProvider, _onTimerChanged);
  }

  final Ref _ref;
  final FeedbackService _feedback;
  bool _armed = false;

  /// Pending stop of the keep-alive service, so an announcement that starts at
  /// the end of the rest is not cut off.
  Timer? _stopServiceTimer;

  bool get _inBackground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state != null && state != AppLifecycleState.resumed;
  }

  /// Whether the end of a rest will speak anything (Settings > Voice).
  bool get _willSpeak {
    final settings = _ref.read(userSettingsProvider);
    return settings.speakReps ||
        settings.speakWeight ||
        settings.speakExerciseName;
  }

  /// True once if the OS alarm was set for the rest that just ended.
  bool takeArmed() {
    final armed = _armed;
    _armed = false;
    return armed;
  }

  void _keepAlive(RestTimerState timer) {
    _stopServiceTimer?.cancel();
    _stopServiceTimer = null;
    if (_willSpeak) {
      _feedback.startRestTimer(timer.endsAt);
    } else {
      _feedback.stopRestTimer();
    }
  }

  void _releaseKeepAlive() {
    _stopServiceTimer?.cancel();
    // Fallback in case no announcement runs (e.g. the rest was skipped): do
    // not keep the process (and the notification) alive for nothing.
    _stopServiceTimer =
        Timer(const Duration(seconds: 15), _feedback.stopRestTimer);
  }

  /// The rest-over announcement has finished (or was skipped): the process no
  /// longer needs to be kept alive.
  void announcementFinished() {
    _stopServiceTimer?.cancel();
    _stopServiceTimer = null;
    _feedback.stopRestTimer();
  }

  void _schedule(RestTimerState timer) {
    final settings = _ref.read(userSettingsProvider);
    _armed = true;
    final now = DateTime.now();
    final tickAts = [
      for (final before in countdownTicks(
        style: settings.countdownStyle,
        seconds: settings.restWarnSeconds,
        totalSeconds: timer.totalSeconds,
      ))
        timer.endsAt.subtract(before),
    ].where((t) => t.isAfter(now)).toList();
    _feedback.scheduleRestEnd(
      endsAt: timer.endsAt,
      tickAts: tickAts,
      sound: settings.sound,
      vibration: settings.vibration,
      title: 'Rest is over',
      body: 'Time for your next set',
    );
  }

  void _onTimerChanged(RestTimerState? previous, RestTimerState? next) {
    if (next == null) {
      _armed = false;
      _feedback.cancelRestEnd();
      _releaseKeepAlive();
    } else {
      // Keeps Dart (and so the spoken announcement) running with the screen
      // off: Android may freeze a background app otherwise.
      _keepAlive(next);
      if (_inBackground) {
        _schedule(next);
      } else if (previous == null) {
        _feedback.requestNotificationPermission();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final timer = _ref.read(restTimerProvider);
    if (state == AppLifecycleState.resumed) {
      _feedback.cancelRestEnd();
      // If the rest already ended, the OS played the beep: stay armed so the
      // foreground timer only announces the next set.
      if (timer == null || timer.remaining() > Duration.zero) _armed = false;
    } else if (timer != null && timer.remaining() > Duration.zero) {
      _keepAlive(timer);
      _schedule(timer);
    }
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopServiceTimer?.cancel();
    _feedback.stopRestTimer();
  }
}

final restAlarmControllerProvider = Provider<RestAlarmController>((ref) {
  final controller = RestAlarmController(ref);
  ref.onDispose(controller.dispose);
  return controller;
});
