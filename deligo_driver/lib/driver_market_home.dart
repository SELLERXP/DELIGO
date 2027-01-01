import 'package:flutter/material.dart';

import 'release_common.dart';
import 'deligo_design.dart';
import 'deligo_vehicles.dart';

/// Informational vehicle compatibility. The server still decides dispatch,
/// allowance, service approval and availability on every request.
bool marketVehicleCompatible(String? vehicle, String service) {
  if (vehicle == null) return false;
  const passenger = {'car', 'comfort_car', 'premium_car', 'minivan', 'minibus'};
  const two = {
    'bicycle',
    'electric_bicycle',
    'motorcycle',
    'electric_motorcycle',
    'scooter',
  };
  const smallCar = {'car', 'comfort_car', 'premium_car', 'minivan'};
  const cargo = {
    'pickup',
    'cargo_van',
    'light_truck',
    'medium_truck',
    'heavy_truck',
  };
  return switch (service) {
    'ride' || 'intercity' => passenger.contains(vehicle),
    'food' =>
      two.contains(vehicle) ||
          smallCar.contains(vehicle) ||
          vehicle == 'cargo_van',
    'parcel' || 'errands' =>
      two.contains(vehicle) ||
          smallCar.contains(vehicle) ||
          cargo.contains(vehicle),
    _ => false,
  };
}

class DriverMarketHome extends StatefulWidget {
  const DriverMarketHome({
    super.key,
    required this.language,
    required this.available,
    required this.busy,
    required this.onAvailability,
    required this.onVehicle,
    required this.onServices,
    required this.onErrands,
    required this.onRequests,
    this.fetchEligibility,
  });
  final int language;
  final bool available, busy;
  final Future<dynamic> Function(String name)? fetchEligibility;
  final VoidCallback onAvailability,
      onVehicle,
      onServices,
      onErrands,
      onRequests;
  @override
  State<DriverMarketHome> createState() => _DriverMarketHomeState();
}

class _DriverMarketHomeState extends State<DriverMarketHome> {
  String? _vehicle;
  Map<String, dynamic>? _errands;
  bool _loading = true, _verified = false, _specialEnabled = false;
  String t(String a, String f, String e) =>
      releaseText(widget.language, a, f, e);
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final vehicle = releaseMap(
        await (widget.fetchEligibility ?? releaseRpc)('deligo_vehicle_self'),
      );
      if (mounted)
        setState(() {
          _verified = vehicle['allowed'] == true;
          _vehicle = vehicle['vehicle_code'] as String?;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _verified = false;
          _vehicle = null;
        });
    }
    try {
      final cat = releaseMap(
        await (widget.fetchEligibility ?? releaseRpc)('deligo_special_catalog'),
      );
      final rows = releaseRows(cat['services']);
      if (mounted)
        setState(() {
          _specialEnabled = cat['allowed'] == true && cat['enabled'] == true;
          _errands = null;
          for (final row in rows) {
            if (row['code'] == 'errands') _errands = row;
          }
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _errands = null;
          _specialEnabled = false;
        });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _row(
    String asset,
    String title,
    String subtitle,
    String status,
    IconData icon,
    VoidCallback action,
    bool eligible,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Material(
      color: const Color(0xFF13263A),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF20344A), Color(0xFF112135)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF33485E)),
        ),
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Image.asset(
                  'assets/deligo_launch/$asset.${asset == 'errands' ? 'webp' : 'png'}',
                  width: 88,
                  height: 62,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                  errorBuilder: (_, error, stack) => SizedBox(
                    width: 88,
                    height: 62,
                    child: Icon(icon, color: deligoEmerald, size: 38),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Color(0xFFD0DFEC),
                          fontSize: 12,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        status,
                        style: TextStyle(
                          color: eligible
                              ? const Color(0xFF6CF5CF)
                              : const Color(0xFFB4C5D7),
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  width: 31,
                  height: 31,
                  decoration: BoxDecoration(
                    color: eligible
                        ? const Color(0xFF0E514D)
                        : const Color(0xFF2C4056),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    eligible
                        ? Icons.check_rounded
                        : Icons.chevron_right_rounded,
                    color: eligible ? const Color(0xFF70F9D4) : Colors.white70,
                    size: 22,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  Widget _base(
    String code,
    String asset,
    String title,
    String subtitle,
    IconData icon,
  ) {
    final match = _verified && marketVehicleCompatible(_vehicle, code);
    return _row(
      asset,
      title,
      subtitle,
      _loading
          ? t('جارٍ التحقق', 'Vérification', 'Checking')
          : !_verified || _vehicle == null
          ? t(
              'راجع المركبة المعتمدة',
              'Vérifiez le véhicule',
              'Check approved vehicle',
            )
          : match
          ? t('متوافق مع المركبة', 'Véhicule compatible', 'Compatible vehicle')
          : t(
              'المركبة غير متوافقة',
              'Véhicule non compatible',
              'Incompatible vehicle',
            ),
      icon,
      widget.onVehicle,
      match,
    );
  }

  @override
  Widget build(BuildContext context) {
    final errands = _specialEnabled && _errands?['enabled'] == true;
    final eligible =
        errands &&
        _errands?['opted_in'] == true &&
        _errands?['approved'] == true;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF061526), Color(0xFF0A1C30), Color(0xFF071525)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  key: const ValueKey('driver-market-scroll'),
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  children: [
                    Text(
                      t('خدماتي', 'Mes services', 'My services'),
                      style: const TextStyle(
                        fontSize: 28,
                        height: 1.12,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      t(
                        'تحدد المركبة المعتمدة والإدارة أهليتك.',
                        'Votre véhicule agréé et le gestionnaire définissent vos services.',
                        'Your approved vehicle and admin determine eligibility.',
                      ),
                      style: const TextStyle(
                        color: Color(0xFFD0DFEC),
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 10,
                          color: widget.available
                              ? deligoEmerald
                              : const Color(0xFF9EACBC),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            widget.available
                                ? t('متصل', 'En ligne', 'Online')
                                : t('غير متصل', 'Hors ligne', 'Offline'),
                            style: TextStyle(
                              color: widget.available
                                  ? deligoEmerald
                                  : Colors.white70,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Flexible(
                          child: TextButton(
                            onPressed: widget.onVehicle,
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFB9D5E9),
                              minimumSize: const Size(0, 40),
                            ),
                            child: Text(
                              vehicleName(widget.language, _vehicle),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _loading ? null : _load,
                          tooltip: t('تحديث', 'Actualiser', 'Refresh'),
                          icon: const Icon(
                            Icons.refresh,
                            color: deligoEmerald,
                            size: 21,
                          ),
                        ),
                      ],
                    ),
                    if (_loading)
                      const LinearProgressIndicator(color: deligoEmerald),
                    const SizedBox(height: 3),
                    _base(
                      'ride',
                      'ride',
                      t('تنقل', 'Course', 'Ride'),
                      t(
                        'نقل الركاب',
                        'Transport de passagers',
                        'Passenger transport',
                      ),
                      Icons.directions_car,
                    ),
                    _base(
                      'food',
                      'food',
                      t('وجبات', 'Repas', 'Food'),
                      t('توصيل الطعام', 'Livraison de repas', 'Food delivery'),
                      Icons.restaurant,
                    ),
                    _base(
                      'parcel',
                      'parcel',
                      t('طرود', 'Colis', 'Parcel'),
                      t(
                        'توصيل الطرود',
                        'Livraison de colis',
                        'Parcel delivery',
                      ),
                      Icons.inventory_2,
                    ),
                    _base(
                      'intercity',
                      'interwilaya',
                      t('بين الولايات', 'Interwilaya', 'Intercity'),
                      t(
                        'رحلات بين المدن',
                        'Trajets interwilayas',
                        'Intercity rides',
                      ),
                      Icons.airport_shuttle,
                    ),
                    _row(
                      'errands',
                      t('مشتريات', 'Courses', 'Errands'),
                      t(
                        'شراء وتوصيل',
                        'Achats et livraisons',
                        'Shopping & delivery',
                      ),
                      _loading
                          ? t('جارٍ التحقق', 'Vérification', 'Checking')
                          : !errands
                          ? t(
                              'غير مفعلة أو غير متاحة',
                              'Service indisponible',
                              'Unavailable',
                            )
                          : eligible
                          ? t('معتمد', 'Agréé', 'Approved')
                          : t(
                              'إدارة طلب الانضمام',
                              'Gérer la demande',
                              'Manage application',
                            ),
                      Icons.shopping_bag_outlined,
                      widget.onErrands,
                      eligible,
                    ),
                    TextButton(
                      onPressed: widget.onServices,
                      style: TextButton.styleFrom(
                        foregroundColor: deligoEmerald,
                      ),
                      child: Text(
                        t(
                          'جميع الخدمات والأهلية',
                          'Tous les services et agréments',
                          'All services and eligibility',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      borderRadius: BorderRadius.circular(21),
                      clipBehavior: Clip.antiAlias,
                      color: const Color(0xFF21E3B5),
                      child: Ink(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: widget.busy
                                ? const [Color(0xFF577A7A), Color(0xFF426565)]
                                : const [Color(0xFF72F6D5), Color(0xFF16DCA9)],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                        child: InkWell(
                          key: const ValueKey('driver-market-availability'),
                          onTap: widget.busy ? null : widget.onAvailability,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 15,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  widget.available
                                      ? Icons.pause_circle_filled
                                      : Icons.play_circle_fill,
                                  color: const Color(0xFF09202C),
                                  size: 28,
                                ),
                                const SizedBox(width: 9),
                                Flexible(
                                  child: Text(
                                    widget.available
                                        ? t(
                                            'إيقاف التوفر',
                                            'Passer hors ligne',
                                            'Go offline',
                                          )
                                        : t(
                                            'بدء التوفر',
                                            'Passer en ligne',
                                            'Go online',
                                          ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Color(0xFF09202C),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 19,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onRequests,
                      style: TextButton.styleFrom(
                        foregroundColor: deligoEmerald,
                        minimumSize: const Size(0, 40),
                      ),
                      child: Text(
                        t(
                          'الطلبات والخريطة',
                          'Courses et carte',
                          'Requests and map',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
