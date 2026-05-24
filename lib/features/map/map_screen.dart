import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:rythere2/features/location/location_repository.dart';
import 'package:rythere2/features/notifications/notification_service.dart';

class MapScreen extends StatefulWidget {
  final void Function(bool dark)? onToggleTheme;
  final bool isDarkMode;

  const MapScreen({super.key, this.onToggleTheme, this.isDarkMode = false});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();
  final LocationRepository _locationRepository = LocationRepository();
  StreamSubscription<Position>? _positionSubscription;

  Position? _currentPosition;
  LatLng? _destination;
  bool _tracking = false;
  bool _permissionGranted = false;
  bool _alerted = false;
  bool _offlineTile = false;
  bool _showCancelRed = false;
  double _radiusMeters = 500;
  double _startTripSlider = 0;
  String _status = 'Request location access to begin.';
  int _selectedIndex = 0; // bottom nav index

  @override
  void initState() {
    super.initState();
    _initializeLocation();
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initializeLocation() async {
    final granted = await _locationRepository.requestPermission();
    if (!mounted) return;

    setState(() {
      _permissionGranted = granted;
      _status = granted ? 'Location permission granted.' : 'Location permission denied.';
    });

    if (!granted) return;

    try {
      final position = await _locationRepository.getCurrentPosition();
      if (!mounted) return;
      setState(() => _currentPosition = position);
      _moveMapToCurrentLocation();
    } catch (_) {
      if (!mounted) return;
      setState(() => _status = 'Unable to fetch current location.');
    }

    _positionSubscription = _locationRepository.getLocationStream().listen(_onLocationUpdate, onError: (error) {
      if (!mounted) return;
      setState(() => _status = 'Location stream error: $error');
    });
  }

  void _onLocationUpdate(Position position) {
    if (!mounted) return;
    final previousDestination = _destination;
    setState(() {
      _currentPosition = position;
      _status = 'Tracking your position.';
    });

    if (_tracking && previousDestination != null) {
      final distance = LocationRepository.distanceBetweenMeters(
        position.latitude,
        position.longitude,
        previousDestination.latitude,
        previousDestination.longitude,
      );

      if (distance <= _radiusMeters && !_alerted) {
        _alerted = true;
        NotificationService.instance.showProximityAlert(distance: distance, radius: _radiusMeters.toInt());
      } else if (distance > _radiusMeters + 25) {
        _alerted = false;
      }
    }
  }

  void _moveMapToCurrentLocation() {
    if (_currentPosition == null) return;
    _mapController.move(LatLng(_currentPosition!.latitude, _currentPosition!.longitude), 15);
  }

  void _setDestination(LatLng point) {
    setState(() {
      _destination = point;
      _alerted = false;
      _status = 'Destination pinned. Slide to start your trip.';
    });
  }

  void _toggleTracking() {
    if (!_permissionGranted || _currentPosition == null || _destination == null) {
      setState(() => _status = 'Allow location access and pin a destination first.');
      return;
    }
    setState(() {
      _tracking = !_tracking;
      _status = _tracking ? 'Tracking is active.' : 'Tracking paused.';
      if (!_tracking) _alerted = false;
    });
  }

  String get _distanceText {
    if (_currentPosition == null || _destination == null) return '--';
    final distance = LocationRepository.distanceBetweenMeters(
      _currentPosition!.latitude,
      _currentPosition!.longitude,
      _destination!.latitude,
      _destination!.longitude,
    );
    return '${distance.toStringAsFixed(0)} m';
  }

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[];
    if (_currentPosition != null) {
      markers.add(Marker(width: 36, height: 36, point: LatLng(_currentPosition!.latitude, _currentPosition!.longitude), child: const Icon(Icons.my_location, color: Colors.blue, size: 28)));
    }
    if (_destination != null) {
      markers.add(Marker(
        width: 84,
        height: 84,
        point: _destination!,
        child: Container(
          decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFFF7A18), border: Border.all(color: Colors.white, width: 4)),
          child: const Center(child: Icon(Icons.directions_bus, color: Colors.white, size: 36)),
        ),
      ));
    }

    final circles = <CircleMarker>[];
    if (_destination != null) {
      circles.add(CircleMarker(point: _destination!, color: const Color(0xFFFF7A18).withAlpha(40), borderStrokeWidth: 2, borderColor: const Color(0xFFDB6A14), useRadiusInMeter: true, radius: _radiusMeters));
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
        onTap: (index) => setState(() => _selectedIndex = index),
        type: BottomNavigationBarType.fixed,
        selectedItemColor: const Color(0xFFFF7A18),
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.bookmark), label: 'Saved'),
          BottomNavigationBarItem(icon: Icon(Icons.timeline), label: 'Timeline'),
          BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }

  Widget _buildHomePage(BuildContext context, List<Marker> markers, List<CircleMarker> circles) {
    return SafeArea(
      child: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _currentPosition != null ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude) : LatLng(14.5995, 120.9842),
                initialZoom: 13,
                onTap: (tapPos, point) {
                  if (!_tracking) {
                    _setDestination(point);
                  } else {
                    setState(() => _status = 'Tracking active — destination locked.');
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.rythere2',
                  errorImage: const AssetImage('assets/offline_tile.png'),
                  errorTileCallback: (tile, error, stackTrace) {
                    if (!_offlineTile) {
                      setState(() {
                        _offlineTile = true;
                        _status = 'Offline tile fallback active.';
                      });
                    }
                  },
                ),
                if (circles.isNotEmpty) CircleLayer(circles: circles),
                MarkerLayer(markers: markers),
              ],
            ),
          ),

          Positioned(
            left: 16,
            right: 16,
            top: 8,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Theme.of(context).colorScheme.primary),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset('assets/app_image.png', fit: BoxFit.cover, errorBuilder: (context, error, stackTrace) => const Center(child: Icon(Icons.image, color: Colors.white))),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text('RYThere', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    ]),
                    Row(children: [
                      if (_tracking)
                        Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: Colors.green.shade600, borderRadius: BorderRadius.circular(20)), child: Row(children: [Container(width: 8, height: 8, decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle)), const SizedBox(width: 6), const Text('Tracking', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600))])),
                      const SizedBox(width: 8),
                      CircleAvatar(backgroundColor: Colors.white.withAlpha(30), child: const Icon(Icons.notifications_none, color: Colors.white)),
                    ])
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withAlpha(20), blurRadius: 8)]),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(children: const [Icon(Icons.search, color: Colors.grey), SizedBox(width: 8), Expanded(child: Text('Search contacts or locations', style: TextStyle(color: Colors.black54)))]),
                ),
              ],
            ),
          ),

          if (_offlineTile)
            Positioned(
              left: 16,
              right: 16,
              top: 130,
              child: Card(
                color: Colors.orange.shade100,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: const [Icon(Icons.wifi_off, color: Colors.orange), SizedBox(width: 10), Expanded(child: Text('Offline tile fallback is active. Your map may still display available tiles.'))]),
                ),
              ),
            ),

          Positioned(
            right: 12,
            top: 140,
            child: Column(children: [
              FloatingActionButton.small(onPressed: _moveMapToCurrentLocation, child: const Icon(Icons.my_location)),
              const SizedBox(height: 8),
              FloatingActionButton.small(onPressed: () {
                final cam = _mapController.camera;
                _mapController.move(cam.center, cam.zoom + 1);
              }, child: const Icon(Icons.add)),
              const SizedBox(height: 8),
              FloatingActionButton.small(onPressed: () {
                final cam = _mapController.camera;
                _mapController.move(cam.center, cam.zoom - 1);
              }, child: const Icon(Icons.remove)),
            ]),
          ),

          Positioned(
            left: 12,
            right: 12,
            bottom: 88,
            child: Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              elevation: 8,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    const Text('Alert Settings', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    Switch(value: _tracking, onChanged: (v) => _toggleTracking()),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: Slider(min: 100, max: 2000, divisions: 19, value: _radiusMeters, label: '${_radiusMeters.toInt()} m', onChanged: (v) => setState(() => _radiusMeters = v))),
                    const SizedBox(width: 8),
                    Column(children: [Text('${_radiusMeters.toInt()} m', style: const TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 4), Text('Current Proximity', style: TextStyle(color: Colors.grey.shade600, fontSize: 12))])
                  ]),
                  const SizedBox(height: 8),
                  const Text('Slide to start trip', style: TextStyle(fontWeight: FontWeight.w600)),
                  Builder(builder: (ctx) {
                    final trackColor = _showCancelRed
                        ? Colors.red
                        : (_startTripSlider >= 100 || _tracking ? Colors.green : Theme.of(context).colorScheme.primary);
                    return SliderTheme(
                      data: SliderTheme.of(ctx).copyWith(
                        trackHeight: 31, // ~10% larger
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 14),
                          activeTrackColor: trackColor,
                          inactiveTrackColor: trackColor.withAlpha(102),
                        thumbColor: trackColor,
                      ),
                      child: Row(children: [
                        Expanded(
                          child: Slider(min: 0, max: 100, divisions: 100, value: _startTripSlider, onChanged: (v) {
                            setState(() => _startTripSlider = v);
                            if (v >= 100 && !_tracking) {
                              setState(() {
                                _tracking = true;
                                _showCancelRed = false;
                                _status = 'Trip started — tracking active.';
                              });
                            }
                          }),
                        ),
                        const SizedBox(width: 8),
                        // Cancel button shown while tracking
                        if (_tracking)
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _tracking = false;
                                _startTripSlider = 0;
                                _showCancelRed = true;
                                _status = 'Tracking cancelled.';
                              });
                              // reset red state after a short moment
                              Future.delayed(const Duration(milliseconds: 1200), () {
                                if (!mounted) return;
                                setState(() => _showCancelRed = false);
                              });
                            },
                            child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(12)), child: const Text('Cancel', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
                          ),
                      ]),
                    );
                  }),
                  const SizedBox(height: 6),
                  Text('Status: $_status', style: TextStyle(color: Colors.grey.shade700)),
                  const SizedBox(height: 6),
                  Text('Distance: $_distanceText', style: const TextStyle(fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedView(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Saved Stops')),
      body: const Center(child: Text('Saved stops will appear here. Use the bottom tabs to switch pages.')),
    );
  }

  Widget _buildTimelineView(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Timeline')),
      body: const Center(child: Text('Timeline / history placeholder')),
    );
  }

  Widget _buildSettingsView(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Dark Mode', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            Switch(value: widget.isDarkMode, onChanged: (v) {
              widget.onToggleTheme?.call(v);
              setState(() {});
            })
          ]),
          const SizedBox(height: 12),
          const Text('App Image Preview', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset('assets/app_image.png', width: 140, height: 140, fit: BoxFit.cover, errorBuilder: (context, error, stackTrace) => Container(color: Colors.grey.shade300, width: 140, height: 140, child: const Icon(Icons.image, size: 48, color: Colors.white))),
          ),
          const SizedBox(height: 16),
          const Text('This app image is stored as an asset, and dark mode is saved automatically for your next launch.'),
        ]),
      ),
    );
  }
}
