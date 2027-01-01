import 'package:flutter/material.dart';

import 'deligo_design.dart';

String marketText(int l, String a, String f, String e) => l == 0
    ? a
    : l == 1
    ? f
    : e;

const marketSky = Color(0xFFE8F4FA);
const _marketCard = Color(0xFFF9FCFE);

class MarketTile extends StatelessWidget {
  const MarketTile({
    super.key,
    required this.label,
    required this.icon,
    this.asset,
    required this.onTap,
  });
  final String label;
  final String? asset;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(21),
      boxShadow: const [
        BoxShadow(
          color: Color(0x12355B78),
          blurRadius: 11,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Material(
      color: _marketCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(21),
        side: const BorderSide(color: Color(0xDFFFFFFF)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .55 : 1,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 5, 9, 9),
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: asset != null
                        ? Image.asset(
                            'assets/deligo_launch/$asset.${asset == 'errands' || asset == 'reserve' ? 'webp' : 'png'}',
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                            errorBuilder: (_, error, stack) =>
                                Icon(icon, color: deligoGreen, size: 48),
                          )
                        : Icon(icon, size: 48, color: deligoGreen),
                  ),
                ),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    height: 1.1,
                    fontWeight: FontWeight.w800,
                    color: deligoInk,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class RiderMarketHome extends StatelessWidget {
  const RiderMarketHome({
    super.key,
    required this.language,
    required this.onRide,
    required this.onFood,
    required this.onParcel,
    required this.onIntercity,
    required this.onErrands,
    required this.onReserve,
    required this.onAll,
    required this.onHome,
    required this.onWork,
    this.homeLabel,
    this.workLabel,
  });
  final int language;
  final VoidCallback? onRide,
      onFood,
      onParcel,
      onIntercity,
      onErrands,
      onReserve,
      onAll,
      onHome,
      onWork;
  final String? homeLabel, workLabel;
  String t(String a, String f, String e) => marketText(language, a, f, e);

  Widget _place(
    String id,
    String title,
    String? value,
    IconData icon,
    VoidCallback? onTap,
  ) => Material(
    color: _marketCard,
    borderRadius: BorderRadius.circular(17),
    child: InkWell(
      key: ValueKey('saved-place-$id'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 13),
        child: Row(
          children: [
            Icon(icon, size: 25, color: deligoInk),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: deligoInk,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    value ?? t('إضافة مكان', 'Ajouter', 'Add place'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: deligoMuted),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: deligoInk),
          ],
        ),
      ),
    ),
  );

  Widget _hero() => Semantics(
    button: onRide != null,
    child: Material(
      color: const Color(0xFFB7E5F8),
      borderRadius: BorderRadius.circular(23),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('market-skyline'),
        onTap: onRide,
        child: SizedBox(
          height: 124,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                'assets/deligo_launch/algiers.webp',
                fit: BoxFit.cover,
                alignment: Alignment.bottomCenter,
                excludeFromSemantics: true,
                errorBuilder: (_, error, stack) => const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFFC7EBFC), Color(0xFFDDF9F0)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xBFE6F6FD), Color(0x00E6F6FD)],
                  ),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.topStart,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 13, 14, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        color: deligoInk,
                        size: 23,
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          t('وين رايح اليوم؟', 'Où allez-vous ?', 'Where to?'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: deligoInk,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            height: 1.12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFFDBF0FA), marketSky, Color(0xFFF0F7F8)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(17) / 17;
        final tileHeight =
            (constraints.maxHeight < 660 ? 111.0 : 123.0) +
            (textScale > 1 ? (textScale - 1).clamp(0.0, 2.0) * 36 : 0);
        return SingleChildScrollView(
          key: const ValueKey('market-home-scroll'),
          padding: const EdgeInsets.fromLTRB(14, 3, 14, 18),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _hero(),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('خدماتنا', 'Services', 'Services'),
                          style: const TextStyle(
                            fontSize: 28,
                            height: 1.12,
                            fontWeight: FontWeight.w800,
                            color: deligoInk,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: onAll,
                        child: Text(t('عرض الكل', 'Tout voir', 'See all')),
                      ),
                    ],
                  ),
                  GridView.count(
                    primary: false,
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    mainAxisExtent: tileHeight.toDouble(),
                    children: [
                      MarketTile(
                        label: t('تنقل', 'Course', 'Ride'),
                        icon: Icons.directions_car_outlined,
                        asset: 'ride',
                        onTap: onRide,
                      ),
                      MarketTile(
                        label: t('وجبات', 'Repas', 'Food'),
                        icon: Icons.restaurant_outlined,
                        asset: 'food',
                        onTap: onFood,
                      ),
                      MarketTile(
                        label: t('طرود', 'Colis', 'Parcel'),
                        icon: Icons.inventory_2_outlined,
                        asset: 'parcel',
                        onTap: onParcel,
                      ),
                      MarketTile(
                        label: t('بين الولايات', 'Interwilaya', 'Intercity'),
                        icon: Icons.airport_shuttle_outlined,
                        asset: 'interwilaya',
                        onTap: onIntercity,
                      ),
                      MarketTile(
                        label: t('مشتريات', 'Courses', 'Errands'),
                        icon: Icons.shopping_basket_outlined,
                        asset: 'errands',
                        onTap: onErrands,
                      ),
                      MarketTile(
                        label: t('حجز موعد', 'Réserver', 'Reserve'),
                        icon: Icons.event_available_outlined,
                        asset: 'reserve',
                        onTap: onReserve,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    t('الأماكن المحفوظة', 'Lieux enregistrés', 'Saved places'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: deligoInk,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (constraints.maxWidth < 325 || textScale > 1.5) ...[
                    _place(
                      'home',
                      t('المنزل', 'Maison', 'Home'),
                      homeLabel,
                      Icons.home_outlined,
                      onHome,
                    ),
                    const SizedBox(height: 8),
                    _place(
                      'work',
                      t('العمل', 'Travail', 'Work'),
                      workLabel,
                      Icons.work_outline,
                      onWork,
                    ),
                  ] else
                    Row(
                      children: [
                        Expanded(
                          child: _place(
                            'home',
                            t('المنزل', 'Maison', 'Home'),
                            homeLabel,
                            Icons.home_outlined,
                            onHome,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _place(
                            'work',
                            t('العمل', 'Travail', 'Work'),
                            workLabel,
                            Icons.work_outline,
                            onWork,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class MarketNavCell extends StatelessWidget {
  const MarketNavCell({
    super.key,
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: active,
    button: true,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 66,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              active && icon == Icons.home_outlined ? Icons.home_rounded : icon,
              color: active ? deligoGreen : deligoInk,
              size: 25,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: active ? deligoGreen : deligoInk,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 5),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: active ? deligoGreen : Colors.transparent,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
