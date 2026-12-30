import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Google Maps URLs do not require an API key.
/// Only the destination is sent after the driver taps a navigation button.
Uri? driverGoogleNavigationUri(String? raw) {
  final xy = raw?.split(',');
  if (xy == null || xy.length != 2) return null;
  final lat = double.tryParse(xy[0].trim());
  final lon = double.tryParse(xy[1].trim());
  if (lat == null || lon == null || !lat.isFinite || !lon.isFinite ||
      lat.abs() > 90 || lon.abs() > 180) return null;
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': '$lat,$lon',
    'travelmode': 'driving',
    'dir_action': 'navigate',
  });
}

class DriverNavigationButtons extends StatelessWidget {
  const DriverNavigationButtons({
    super.key, required this.language, required this.pickup,
    required this.destination,
  });
  final int language;
  final String? pickup, destination;
  String t(String a, String f, String e) =>
      [a, f, e][language.clamp(0, 2).toInt()];

  Future<void> open(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t(
      'تعذر فتح Google Maps. تحقق من الاتصال أو تثبيت التطبيق.',
      'Impossible d’ouvrir Google Maps. Vérifiez la connexion ou l’application.',
      'Could not open Google Maps. Check the connection or app.',
    ))));
  }

  @override
  Widget build(BuildContext context) {
    final pickupUri = driverGoogleNavigationUri(pickup);
    final destinationUri = driverGoogleNavigationUri(destination);
    if (pickupUri == null && destinationUri == null) return const SizedBox.shrink();
    return Wrap(spacing: 8, runSpacing: 8, children: [
      if (pickupUri != null)
        OutlinedButton.icon(
          onPressed: () => open(context, pickupUri),
          icon: const Icon(Icons.navigation_outlined),
          label: Text(t('الملاحة إلى الزبون · Google Maps',
            'Vers le client · Google Maps', 'To pickup · Google Maps')),
        ),
      if (destinationUri != null)
        OutlinedButton.icon(
          onPressed: () => open(context, destinationUri),
          icon: const Icon(Icons.directions_outlined),
          label: Text(t('الملاحة إلى الوجهة · Google Maps',
            'Vers la destination · Google Maps', 'To destination · Google Maps')),
        ),
    ]);
  }
}
