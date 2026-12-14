import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';

/// While a staff member is checked in, reports the phone's location when the
/// app opens or returns to the foreground, and every 15 minutes while it stays
/// open. If they are then checked out automatically (no check-out from the
/// phone), the server records this last known location as the check-out
/// location.
///
/// Foreground only, using the location permission already granted for
/// check-in — it never prompts and never tracks in the background.
class AttendanceLocationReporter with WidgetsBindingObserver {
  AttendanceLocationReporter(this._controller);

  final AppController _controller;
  Timer? _timer;
  DateTime? _lastReport;
  bool _reporting = false;
  bool _started = false;

  static const Duration _interval = Duration(minutes: 15);
  static const Duration _minGap = Duration(minutes: 5);

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(_interval, (_) => report());
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(report());
  }

  /// Sends the current location when checked in; silently does nothing
  /// otherwise (signed out, not checked in, no permission, no fix).
  Future<void> report({bool force = false}) async {
    if (_reporting || !_controller.data.isSignedIn) return;
    final today = _controller.repository.cachedToday;
    if (today == null || !today.isCheckedIn || today.isCheckedOut) return;
    final last = _lastReport;
    if (!force && last != null && DateTime.now().difference(last) < _minGap) return;
    _reporting = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return;
      }
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 15),
          ),
        );
      } catch (_) {
        position = await Geolocator.getLastKnownPosition();
      }
      if (position == null) return;
      await _controller.repository.reportAttendanceLocation(
        latitude: position.latitude,
        longitude: position.longitude,
      );
      _lastReport = DateTime.now();
    } catch (error) {
      debugPrint('Attendance location report failed: $error');
    } finally {
      _reporting = false;
    }
  }
}
