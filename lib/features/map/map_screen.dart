import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rythere2/features/location/location_repository.dart';
import 'package:rythere2/features/notifications/notification_service.dart';

/// Status states for the tracking system
enum TrackingStatus {
  idle,
  permissionDenied,
  locating,
  ready,
  tracking,
  approaching,
  arrived,
  error,
}

class MapScreen extends StatefulWidget {
  final void Function(bool dark)? onToggleTheme;
  final bool isDarkMode;

  const MapScreen({super.key, this.onToggleTheme, this.isDarkMode = false});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with TickerProviderStateMixin {
  final MapController _mapController = MapController();
  final LocationRepository _locationRepository = LocationRepository();
  StreamSubscription<Position>? _positionSubscription;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  Position? _currentPosition;
  LatLng? _destination;
  TrackingStatus _status = TrackingStatus.locating;
  bool _permissionGranted = false;
  bool _proximityAlertsEnabled = true;
  bool _hapticFeedbackEnabled = true;
  bool _alarmSoundEnabled = true;
  bool _alarmVibrateEnabled = true;
  int _alarmSnoozeMinutes = 5;
  bool _arrivalAlarmAcknowledged = false;
  double _radiusMeters = 500;
  int _selectedIndex = 0;
  String? _errorMessage;
  DateTime? _lastAlertTime;
  Timer? _snoozeTimer;

  // Animation for destination marker
  late AnimationController _destinationBounceController;
  late Animation<double> _destinationBounceAnimation;

  @override
  void initState() {
    super.initState();
    _setupAnimations();
    _loadSettingsPreferences();
    _initializeLocation();
  }

  Future<void> _loadSettingsPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    setState(() {
      _proximityAlertsEnabled = prefs.getBool('proximity_alerts_enabled') ?? true;
      _hapticFeedbackEnabled = prefs.getBool('haptic_feedback_enabled') ?? true;
      _alarmSoundEnabled = prefs.getBool('alarm_sound_enabled') ?? true;
      _alarmVibrateEnabled = prefs.getBool('alarm_vibrate_enabled') ?? true;
      _alarmSnoozeMinutes = prefs.getInt('alarm_snooze_minutes') ?? 5;
    });
  }

  Future<void> _savePreference(String key, Object value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value is bool) {
      await prefs.setBool(key, value);
    } else if (value is int) {
      await prefs.setInt(key, value);
    }
  }

  void _setProximityAlertsEnabled(bool enabled) {
    if (!mounted) return;
    _feedbackLightImpact();
    setState(() => _proximityAlertsEnabled = enabled);
    _savePreference('proximity_alerts_enabled', enabled);
  }

  void _setHapticFeedbackEnabled(bool enabled) {
    if (!mounted) return;
    setState(() => _hapticFeedbackEnabled = enabled);
    _savePreference('haptic_feedback_enabled', enabled);
  }

  void _setAlarmSoundEnabled(bool enabled) {
    if (!mounted) return;
    setState(() => _alarmSoundEnabled = enabled);
    _savePreference('alarm_sound_enabled', enabled);
  }

  void _setAlarmVibrateEnabled(bool enabled) {
    if (!mounted) return;
    setState(() => _alarmVibrateEnabled = enabled);
    _savePreference('alarm_vibrate_enabled', enabled);
  }

  void _setAlarmSnoozeMinutes(int minutes) {
    if (!mounted) return;
    setState(() => _alarmSnoozeMinutes = minutes);
    _savePreference('alarm_snooze_minutes', minutes);
  }

  void _clearSnoozeTimer() {
    _snoozeTimer?.cancel();
    _snoozeTimer = null;
  }

  void _feedbackLightImpact() {
    if (_hapticFeedbackEnabled) {
      HapticFeedback.lightImpact();
    }
  }

  void _feedbackMediumImpact() {
    if (_hapticFeedbackEnabled) {
      HapticFeedback.mediumImpact();
    }
  }

  void _setupAnimations() {
    // Pulse animation for tracking indicator
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.3, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // Bounce animation for destination marker
    _destinationBounceController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );

    _destinationBounceAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _destinationBounceController,
        curve: Curves.elasticOut,
      ),
    );
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _pulseController.dispose();
    _destinationBounceController.dispose();
    super.dispose();
  }

  bool get _isTracking => _status == TrackingStatus.tracking || _status == TrackingStatus.approaching || _status == TrackingStatus.arrived;

  Future<void> _initializeLocation() async {
    setState(() {
      _status = TrackingStatus.locating;
      _errorMessage = null;
    });

    try {
      final granted = await _locationRepository.requestPermission();
      if (!mounted) return;

      if (!granted) {
        setState(() {
          _status = TrackingStatus.permissionDenied;
          _permissionGranted = false;
          _errorMessage = 'Location permission is required to use this app.';
        });
        return;
      }

      setState(() {
        _permissionGranted = true;
      });

      final position = await _locationRepository.getCurrentPosition();
      if (!mounted) return;

      setState(() {
        _currentPosition = position;
        _status = TrackingStatus.ready;
      });

      _moveMapToCurrentLocation();

      _positionSubscription = _locationRepository.getLocationStream().listen(
        _onLocationUpdate,
        onError: (error) {
          if (!mounted) return;
          setState(() {
            _status = TrackingStatus.error;
            _errorMessage = 'Location updates failed: $error';
          });
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = TrackingStatus.error;
        _errorMessage = 'Failed to initialize location: $e';
      });
    }
  }

  void _onLocationUpdate(Position position) {
    if (!mounted) return;

    final previousStatus = _status;
    double? distanceToDestination;

    if (_destination != null) {
      distanceToDestination = LocationRepository.distanceBetweenMeters(
        position.latitude,
        position.longitude,
        _destination!.latitude,
        _destination!.longitude,
      );
    }

    setState(() {
      _currentPosition = position;

      if (_isTracking && _destination != null && distanceToDestination != null) {
        if (distanceToDestination <= _radiusMeters * 0.3) {
          _status = TrackingStatus.arrived;
        } else if (distanceToDestination <= _radiusMeters) {
          _status = TrackingStatus.approaching;
        } else {
          _status = TrackingStatus.tracking;
        }

        // Show notification when entering proximity zone
        if (distanceToDestination <= _radiusMeters) {
          _showProximityNotification(distanceToDestination);
        }
      } else if (!_isTracking) {
        _status = TrackingStatus.ready;
      }

      if (_status != TrackingStatus.arrived) {
        _arrivalAlarmAcknowledged = false;
      }
    });

    // Animate destination marker when first set
    if (previousStatus == TrackingStatus.ready && _status == TrackingStatus.tracking) {
      _destinationBounceController.forward(from: 0);
    }

    if (_status == TrackingStatus.arrived && !_arrivalAlarmAcknowledged) {
      _triggerArrivalAlarm();
    }
  }

  void _showProximityNotification(double distance) {
    // Debounce notifications - only show every 30 seconds
    final now = DateTime.now();
    if (!_proximityAlertsEnabled) {
      return;
    }

    if (_lastAlertTime == null || now.difference(_lastAlertTime!).inSeconds >= 30) {
      _lastAlertTime = now;
      NotificationService.instance.showProximityAlert(
        distance: distance,
        radius: _radiusMeters.toInt(),
      );
      _feedbackMediumImpact();
    }
  }

  void _triggerArrivalAlarm() {
    _arrivalAlarmAcknowledged = true;
    _clearSnoozeTimer();

    final double distance = _currentPosition == null || _destination == null
        ? 0.0
        : LocationRepository.distanceBetweenMeters(
            _currentPosition!.latitude,
            _currentPosition!.longitude,
            _destination!.latitude,
            _destination!.longitude,
          );

    NotificationService.instance.showArrivalNotification(
      distance: distance,
      playSound: _alarmSoundEnabled,
      enableVibration: _alarmVibrateEnabled,
    );

    _showArrivalAlarmDialog();
  }

  void _showArrivalAlarmDialog() {
    if (!mounted) return;

    showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Arrival Alarm'),
          content: Text('You have arrived at your destination. Snooze or dismiss the alarm.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _scheduleSnooze();
              },
              child: const Text('Snooze'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                _completeArrivalAlarm();
              },
              child: const Text('Done'),
            ),
          ],
        );
      },
    );
  }

  void _scheduleSnooze() {
    _clearSnoozeTimer();
    _snoozeTimer = Timer(Duration(minutes: _alarmSnoozeMinutes), () {
      _arrivalAlarmAcknowledged = false;
      if (_status == TrackingStatus.arrived) {
        _triggerArrivalAlarm();
      }
    });
    _showSnackBar('Alarm snoozed for $_alarmSnoozeMinutes minutes');
  }

  void _completeArrivalAlarm() {
    _clearSnoozeTimer();
    _showSnackBar('Arrival alarm dismissed');
  }

  void _moveMapToCurrentLocation() {
    if (_currentPosition == null) return;
    _mapController.move(
      LatLng(_currentPosition!.latitude, _currentPosition!.longitude),
      15,
    );
  }

  void _setDestination(LatLng point) {
    if (_isTracking) {
      _showSnackBar('Stop tracking before selecting a new destination', isError: true);
      return;
    }

    _feedbackLightImpact();

    setState(() {
      _destination = point;
      _status = TrackingStatus.ready;
      _lastAlertTime = null;
    });

    _destinationBounceController.forward(from: 0);

    // Center map on destination with animation
    _mapController.move(point, math.max(_mapController.camera.zoom, 14));

    _showSnackBar('Destination set! Tap "Start Tracking" to begin.');
  }

  void _clearDestination() {
    if (_isTracking) {
      _showSnackBar('Stop tracking before clearing destination', isError: true);
      return;
    }

    _feedbackLightImpact();

    setState(() {
      _destination = null;
      _status = TrackingStatus.ready;
      _lastAlertTime = null;
    });

    _showSnackBar('Destination cleared');
  }

  void _toggleTracking() {
    _feedbackMediumImpact();

    if (_isTracking) {
      _stopTracking();
      return;
    }

    _startTracking();
  }

  void _startTracking() {
    if (!_permissionGranted) {
      _showSnackBar('Location permission is required', isError: true);
      return;
    }

    if (_currentPosition == null) {
      _showSnackBar('Waiting for location...', isError: true);
      return;
    }

    if (_destination == null) {
      _showSnackBar('Please tap the map to set a destination first', isError: true);
      return;
    }

    setState(() {
      _status = TrackingStatus.tracking;
      _lastAlertTime = null;
    });

    _destinationBounceController.forward(from: 0);
    _showSnackBar('Tracking started! We\'ll notify you when you approach your destination.');
  }

  void _stopTracking() {
    _feedbackMediumImpact();

    setState(() {
      _status = TrackingStatus.ready;
    });

    _showSnackBar('Tracking stopped');
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  String get _statusMessage {
    switch (_status) {
      case TrackingStatus.locating:
        return 'Getting your location...';
      case TrackingStatus.permissionDenied:
        return 'Location permission denied. Enable it in settings.';
      case TrackingStatus.ready:
        return _destination == null ? 'Tap the map to set your destination' : 'Ready to start tracking';
      case TrackingStatus.tracking:
        return 'Tracking your journey...';
      case TrackingStatus.approaching:
        return 'You\'re approaching your destination!';
      case TrackingStatus.arrived:
        return 'You\'ve arrived at your destination!';
      case TrackingStatus.error:
        return _errorMessage ?? 'An error occurred';
      case TrackingStatus.idle:
        return 'Tap the map to begin';
    }
  }

  String get _distanceText {
    if (_currentPosition == null || _destination == null) return '--';
    final distance = LocationRepository.distanceBetweenMeters(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
      _destination!.latitude,
      _destination!.longitude,
    );
    if (distance < 1000) {
      return '${distance.toStringAsFixed(0)} m';
    }
    return '${(distance / 1000).toStringAsFixed(1)} km';
  }

  Color get _statusColor {
    switch (_status) {
      case TrackingStatus.tracking:
        return Colors.green;
      case TrackingStatus.approaching:
        return Colors.orange;
      case TrackingStatus.arrived:
        return Colors.green.shade700;
      case TrackingStatus.error:
      case TrackingStatus.permissionDenied:
        return Colors.red;
      default:
        return Theme.of(context).colorScheme.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[];
    if (_currentPosition != null) {
      markers.add(
        Marker(
          width: 44,
          height: 44,
          point: LatLng(_currentPosition!.latitude, _currentPosition!.longitude),
          child: AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (context, child) {
              return CustomPaint(
                size: const Size(44, 44),
                painter: _CurrentLocationPainter(opacity: _pulseAnimation.value),
              );
            },
          ),
        ),
      );
    }

    if (_destination != null) {
      markers.add(
        Marker(
          width: 56,
          height: 56,
          point: _destination!,
          child: ScaleTransition(
            scale: _destinationBounceAnimation,
            child: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFFF7A18),
                border: Border.all(color: Colors.white, width: 2.5),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFF7A18).withValues(alpha: 0.35),
                    blurRadius: 10,
                    spreadRadius: 1.5,
                  ),
                ],
              ),
              child: const Center(
                child: Icon(Icons.directions_bus, color: Colors.white, size: 24),
              ),
            ),
          ),
        ),
      );
    }

    final circles = <CircleMarker>[];
    if (_destination != null) {
      circles.add(
        CircleMarker(
          point: _destination!,
          color: _isTracking
              ? const Color(0xFFFF7A18).withValues(alpha: 0.15)
              : const Color(0xFFFF7A18).withValues(alpha: 0.08),
          borderStrokeWidth: 2,
          borderColor: _isTracking ? const Color(0xFFFF7A18) : Colors.orangeAccent,
          useRadiusInMeter: true,
          radius: _radiusMeters,
        ),
      );
    }

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          _buildHomePage(context, markers, circles),
          _buildSavedView(context),
          _buildTimelineView(context),
          _buildSettingsView(context),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) {
          _feedbackLightImpact();
          setState(() => _selectedIndex = index);
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.gps_fixed), label: 'Track'),
          BottomNavigationBarItem(icon: Icon(Icons.bookmark_border), label: 'Saved'),
          BottomNavigationBarItem(icon: Icon(Icons.history), label: 'History'),
          BottomNavigationBarItem(icon: Icon(Icons.settings_outlined), label: 'Settings'),
        ],
      ),
    );
  }

  Widget _buildHomePage(BuildContext context, List<Marker> markers, List<CircleMarker> circles) {
    final isTracking = _isTracking;
    final hasDestination = _destination != null;

    return SafeArea(
      child: Stack(
        children: [
          // Map
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _currentPosition != null
                    ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
                    : const LatLng(14.5995, 120.9842),
                initialZoom: 13,
                onTap: (tapPos, point) => _setDestination(point),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all,
                ),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.rythere2',
                  errorImage: const AssetImage('assets/offline_tile.png'),
                ),
                if (circles.isNotEmpty) CircleLayer(circles: circles),
                MarkerLayer(markers: markers),
              ],
            ),
          ),

          // Top App Bar
          Positioned(
            left: 16,
            right: 16,
            top: 8,
            child: _buildTopBar(context),
          ),

          // Map Controls
          Positioned(
            right: 12,
            top: 140,
            child: _buildMapControls(context),
          ),

          // Status Indicator
          if (_isTracking)
            Positioned(
              left: 16,
              right: 16,
              top: 80,
              child: _buildTrackingIndicator(context),
            ),

          // Bottom Control Panel
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildBottomPanel(context, isTracking, hasDestination),
          ),

          // Loading Overlay
          if (_status == TrackingStatus.locating) _buildLoadingOverlay(),

          // Permission Denied Overlay
          if (_status == TrackingStatus.permissionDenied) _buildPermissionDeniedOverlay(),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: Theme.of(context).colorScheme.primary,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                'assets/app_image.png',
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => const Icon(Icons.map, color: Colors.white),
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Text('RYThere', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          const Spacer(),
          // Notification bell
          Stack(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.notifications_none, size: 20, color: Theme.of(context).colorScheme.onSurface),
              ),
              if (_status == TrackingStatus.approaching || _status == TrackingStatus.arrived)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTrackingIndicator(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: _statusColor.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _statusColor.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _pulseAnimation,
            builder: (context, _) {
              return Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: _statusColor.withValues(alpha: _pulseAnimation.value),
                  shape: BoxShape.circle,
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          Text(
            _statusMessage,
            style: TextStyle(
              color: _statusColor,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapControls(BuildContext context) {
    return Column(
      children: [
        _buildFab(
          icon: Icons.my_location,
          onPressed: () {
            HapticFeedback.lightImpact();
            _moveMapToCurrentLocation();
          },
          tooltip: 'Go to current location',
        ),
        const SizedBox(height: 8),
        _buildFab(
          icon: Icons.add,
          onPressed: () {
            _feedbackLightImpact();
            final cam = _mapController.camera;
            _mapController.move(cam.center, cam.zoom + 1);
          },
          tooltip: 'Zoom in',
        ),
        const SizedBox(height: 8),
        _buildFab(
          icon: Icons.remove,
          onPressed: () {
            _feedbackLightImpact();
            final cam = _mapController.camera;
            _mapController.move(cam.center, cam.zoom - 1);
          },
          tooltip: 'Zoom out',
        ),
      ],
    );
  }

  Widget _buildFab({required IconData icon, required VoidCallback onPressed, String? tooltip}) {
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(14),
        ),
        child: IconButton(
          icon: Icon(icon, size: 22),
          onPressed: onPressed,
          tooltip: tooltip,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildBottomPanel(BuildContext context, bool isTracking, bool hasDestination) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle bar
              Center(
                child: Container(
                  width: 32,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Distance display
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Distance to destination',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: Colors.grey.shade600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _distanceText,
                        style: Theme.of(context).textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: hasDestination ? _statusColor : Colors.grey,
                        ),
                      ),
                    ],
                  ),
                  if (hasDestination && isTracking)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: _statusColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.near_me, size: 16, color: _statusColor),
                          const SizedBox(width: 4),
                          Text(
                            '${_radiusMeters.toInt()}m radius',
                            style: TextStyle(color: _statusColor, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 20),

              // Radius slider (only when not tracking)
              if (!isTracking) ...[
                Row(
                  children: [
                    const Icon(Icons.radar, size: 20, color: Colors.grey),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Slider(
                        value: _radiusMeters,
                        min: 100,
                        max: 2000,
                        divisions: 19,
                        label: '${_radiusMeters.toInt()}m',
                        onChanged: (value) {
                          _feedbackLightImpact();
                          setState(() => _radiusMeters = value);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 50,
                      child: Text(
                        '${_radiusMeters.toInt()}m',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 16),

              // Action buttons
              Row(
                children: [
                  if (hasDestination && !isTracking)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _clearDestination,
                        icon: const Icon(Icons.clear),
                        label: const Text('Clear'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  if (hasDestination && !isTracking) const SizedBox(width: 12),
                  Expanded(
                    flex: hasDestination && !isTracking ? 2 : 1,
                    child: ElevatedButton.icon(
                      onPressed: _toggleTracking,
                      icon: Icon(isTracking ? Icons.stop : Icons.play_arrow),
                      label: Text(isTracking ? 'Stop Tracking' : 'Start Tracking'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isTracking ? Colors.red : Theme.of(context).colorScheme.secondary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // Status text
              Center(
                child: Text(
                  _statusMessage,
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 13,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black45,
        child: Center(
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 40),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 20),
                  const Text(
                    'Getting your location...',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Please wait while we initialize',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPermissionDeniedOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black45,
        child: Center(
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.location_off, size: 48, color: Colors.orange.shade700),
                  const SizedBox(height: 16),
                  const Text(
                    'Location Access Required',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Please enable location permissions to use this app.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _initializeLocation,
                          child: const Text('Retry'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () {
                            // Could navigate to app settings
                            _showSnackBar('Please enable location in device settings');
                          },
                          child: const Text('Settings'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSavedView(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Saved Locations')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.bookmark_border, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text(
              'No saved locations yet',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              'Save your frequent destinations for quick access',
              style: TextStyle(color: Colors.grey.shade400),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineView(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Trip History')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.history, size: 64, color: Colors.grey.shade300),
            const SizedBox(height: 16),
            Text(
              'No trip history yet',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              'Your completed trips will appear here',
              style: TextStyle(color: Colors.grey.shade400),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsView(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildSettingsCard(
            context,
            title: 'Appearance',
            children: [
              _buildSettingsTile(
                icon: Icons.dark_mode_outlined,
                title: 'Dark Mode',
                subtitle: 'Switch between light and dark themes',
                trailing: Switch(
                  value: widget.isDarkMode,
                  onChanged: (value) {
                    _feedbackLightImpact();
                    widget.onToggleTheme?.call(value);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildSettingsCard(
            context,
            title: 'Notifications',
            children: [
              _buildSettingsTile(
                icon: Icons.notifications_outlined,
                title: 'Proximity Alerts',
                subtitle: 'Get notified when approaching destinations',
                trailing: Switch(
                  value: _proximityAlertsEnabled,
                  onChanged: _setProximityAlertsEnabled,
                ),
              ),
              _buildSettingsTile(
                icon: Icons.vibration,
                title: 'Haptic Feedback',
                subtitle: 'Vibrate on interactions',
                trailing: Switch(
                  value: _hapticFeedbackEnabled,
                  onChanged: _setHapticFeedbackEnabled,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildSettingsCard(
            context,
            title: 'Alarm',
            children: [
              _buildSettingsTile(
                icon: Icons.alarm,
                title: 'Alarm Sound',
                subtitle: 'Play sound when arrival alarm triggers',
                trailing: Switch(
                  value: _alarmSoundEnabled,
                  onChanged: _setAlarmSoundEnabled,
                ),
              ),
              _buildSettingsTile(
                icon: Icons.vibration,
                title: 'Vibrate on Arrival',
                subtitle: 'Vibrate when the alarm sounds',
                trailing: Switch(
                  value: _alarmVibrateEnabled,
                  onChanged: _setAlarmVibrateEnabled,
                ),
              ),
              _buildSettingsTile(
                icon: Icons.snooze,
                title: 'Snooze Length',
                subtitle: '$_alarmSnoozeMinutes minutes',
                trailing: DropdownButton<int>(
                  value: _alarmSnoozeMinutes,
                  items: const [5, 10, 15]
                      .map(
                        (minutes) => DropdownMenuItem<int>(
                          value: minutes,
                          child: Text('${minutes}m'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      _setAlarmSnoozeMinutes(value);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildSettingsCard(
            context,
            title: 'About',
            children: [
              _buildSettingsTile(
                icon: Icons.info_outline,
                title: 'Version',
                subtitle: '1.0.0',
                trailing: const SizedBox.shrink(),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Center(
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset(
                    'assets/app_image.png',
                    width: 80,
                    height: 80,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'RYThere',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Your travel companion',
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard(BuildContext context, {required String title, required List<Widget> children}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required Widget trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}

class _CurrentLocationPainter extends CustomPainter {
  _CurrentLocationPainter({required this.opacity});

  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final ringPaint = Paint()
      ..color = Colors.blue.withValues(alpha: opacity * 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;

    final fillPaint = Paint()
      ..color = Colors.blue.withValues(alpha: opacity * 0.18)
      ..style = PaintingStyle.fill;

    final headPaint = Paint()..color = Colors.lightBlueAccent;
    final bodyPaint = Paint()
      ..color = Colors.lightBlueAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(center, size.width * 0.42, fillPaint);
    canvas.drawCircle(center, size.width * 0.42, ringPaint);

    final headCenter = Offset(size.width / 2, size.height * 0.26);
    final headRadius = size.width * 0.12;
    canvas.drawCircle(headCenter, headRadius, headPaint);

    final bodyTop = Offset(size.width / 2, size.height * 0.38);
    final bodyBottom = Offset(size.width / 2, size.height * 0.65);
    canvas.drawLine(bodyTop, bodyBottom, bodyPaint);

    final leftArmEnd = Offset(size.width * 0.28, size.height * 0.52);
    final rightArmEnd = Offset(size.width * 0.72, size.height * 0.52);
    canvas.drawLine(bodyTop.translate(0, size.height * 0.08), leftArmEnd, bodyPaint);
    canvas.drawLine(bodyTop.translate(0, size.height * 0.08), rightArmEnd, bodyPaint);

    final leftLegEnd = Offset(size.width * 0.32, size.height * 0.91);
    final rightLegEnd = Offset(size.width * 0.68, size.height * 0.91);
    canvas.drawLine(bodyBottom, leftLegEnd, bodyPaint);
    canvas.drawLine(bodyBottom, rightLegEnd, bodyPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
