import 'package:flutter/material.dart';
import 'driver_api.dart';
import 'driver_simulation.dart';
import 'driver_device_tracking.dart';

/// One visible sharing mode. Switching disposes the previous widget and stops
/// its stream/lease. The backend prevents concurrent device/simulation writes.
class DriverTrackingPanel extends StatefulWidget {
  const DriverTrackingPanel({
    super.key,
    required this.ride,
    required this.apiKey,
    required this.language,
  });
  final TestRide ride;
  final String apiKey;
  final int language;

  @override
  State<DriverTrackingPanel> createState() => _DriverTrackingPanelState();
}

class _DriverTrackingPanelState extends State<DriverTrackingPanel> {
  bool _device = false;
  String tr(String ar, String fr, String en) => [ar, fr, en][widget.language];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(tr('نوع مشاركة الموقع', 'Type de suivi', 'Location sharing mode'),
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 6, children: [
        ChoiceChip(
          label: Text(tr('محاكاة', 'Simulation', 'Simulation')),
          avatar: const Icon(Icons.route_rounded, size: 19),
          selected: !_device,
          onSelected: (selected) { if (selected) setState(() => _device = false); },
        ),
        ChoiceChip(
          label: Text(tr('موقع الجهاز', 'Position appareil', 'Device location')),
          avatar: const Icon(Icons.my_location_rounded, size: 19),
          selected: _device,
          onSelected: (selected) { if (selected) setState(() => _device = true); },
        ),
      ]),
      const SizedBox(height: 14),
      if (_device)
        DriverDeviceTracking(key: ValueKey('device-${widget.ride.id}'),
          ride: widget.ride, apiKey: widget.apiKey, language: widget.language)
      else
        DriverSimulation(key: ValueKey('sim-${widget.ride.id}'),
          ride: widget.ride, apiKey: widget.apiKey, language: widget.language),
    ],
  );
}
