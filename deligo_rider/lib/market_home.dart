import 'package:flutter/material.dart';

import 'deligo_design.dart';

String marketText(int l, String a, String f, String e) => l == 0
    ? a
    : l == 1
    ? f
    : e;

const marketSky = Color(0xFFF6F5F0);
const _marketCard = Colors.white;

/// The tile's tap target is the entire surface, not only its illustration.
class MarketTile extends StatelessWidget {
  const MarketTile({super.key, required this.label, required this.icon,
    this.asset, required this.onTap, this.subtitle = '', this.featured = false,
    this.compact = false});
  final String label, subtitle;
  final String? asset;
  final IconData icon;
  final VoidCallback? onTap;
  final bool featured, compact;
  @override
  Widget build(BuildContext context) {
    final ink = featured ? Colors.white : deligoInk;
    final image = asset == null ? Icon(icon, color: ink, size: 42) :
      Image.asset('assets/deligo_launch/$asset.${asset == 'errands' || asset == 'reserve' ? 'webp' : 'png'}',
        fit: BoxFit.contain, excludeFromSemantics: true,
        errorBuilder: (_, error, stack) => Icon(icon, color: ink, size: 42));
    return Material(
      color: featured ? deligoGreen : _marketCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: featured ? deligoGreen : deligoLine)),
      child: InkWell(onTap: onTap, child: Opacity(opacity: onTap == null ? .5 : 1,
        child: Padding(padding: EdgeInsets.all(featured ? 14 : 11),
          child: LayoutBuilder(builder: (context, c) {
            final words = Column(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink, fontSize: featured ? 23 : 15, fontWeight: FontWeight.w800, height: 1.15)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: featured ? const Color(0xFFD7F5E7) : deligoMuted, fontSize: 11, height: 1.2)),
                ],
              ]);
            if (compact || c.maxWidth < 180) {
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                words, const SizedBox(height: 4), Expanded(child: Align(alignment: AlignmentDirectional.bottomEnd, child: image)),
              ]);
            }
            return Row(children: [Expanded(flex: 5, child: words),
              const SizedBox(width: 8), Expanded(flex: 5, child: image)]);
          }),
        ),
      )),
    );
  }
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
    this.pickupLabel,
    this.mapPreview,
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
  final String? homeLabel, workLabel, pickupLabel;
  final Widget? mapPreview;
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

  Widget _hero() => Material(
    color: Colors.white, borderRadius: BorderRadius.circular(16),
    child: InkWell(key: const ValueKey('market-skyline'), onTap: onRide,
      borderRadius: BorderRadius.circular(16),
      child: Container(padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(border: Border.all(color: deligoLine),
          borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          const Icon(Icons.search_rounded, size: 26, color: deligoGreen),
          const SizedBox(width: 10),
          Expanded(child: Text(t('وين رايح اليوم؟','Où allons-nous ?','Where to?'),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17))),
          const Icon(Icons.arrow_forward_rounded, color: deligoGreen),
        ]),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: marketSky,
    child: LayoutBuilder(builder: (context, constraints) {
      final scale=MediaQuery.textScalerOf(context).scale(16)/16;
      final extra=((scale-1).clamp(0.0,2.0)*44).toDouble();
      Widget tile(String label, String description, IconData icon, String asset,
        VoidCallback? callback, {bool featured=false, bool compact=false}) =>
          MarketTile(label:label,subtitle:description,icon:icon,asset:asset,
            onTap:callback,featured:featured,compact:compact);
      return SingleChildScrollView(
        key: const ValueKey('market-home-scroll'),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
        child: Center(child: ConstrainedBox(constraints:const BoxConstraints(maxWidth:680),
          child: Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(t('مرحبًا بك','Bienvenue','Welcome'),
              style:const TextStyle(fontSize:25,fontWeight:FontWeight.w800,color:deligoInk)),
            const SizedBox(height:4),
            Text(t('تنقّل واطلب ما تحتاجه من مكان واحد.','Vos trajets et livraisons, au même endroit.','Your rides and deliveries, in one place.'),
              style:const TextStyle(color:deligoMuted,fontSize:13)),
            const SizedBox(height:12),
            Material(color:Colors.white,borderRadius:BorderRadius.circular(15),child:ListTile(
              key:const ValueKey('flow-pickup'),onTap:onRide,leading:const Icon(Icons.location_on_outlined,color:deligoGreen),
              title:Text(t('مكان الانطلاق','Prise en charge','Pickup'),style:const TextStyle(fontSize:12,color:deligoMuted)),
              subtitle:Text(pickupLabel??t('حدد مكان الانطلاق','Choisir un lieu','Choose a location'),
                style:const TextStyle(fontWeight:FontWeight.w700,color:deligoInk)),
              trailing:const Icon(Icons.chevron_right_rounded),
            )),
            const SizedBox(height:8),_hero(),
            if(mapPreview!=null)...[const SizedBox(height:10),mapPreview!],
            const SizedBox(height:12),
            Row(children:[Expanded(child:Text(t('الخدمات','Services','Services'),style:const TextStyle(fontSize:21,fontWeight:FontWeight.w800))),
              TextButton(onPressed:onAll,child:Text(t('عرض الكل','Tout voir','See all')))]),
            SizedBox(height:112+extra,child:tile(t('تنقل','Course','Ride'),
              t('احجز رحلتك','Réserver un trajet','Book a ride'),Icons.directions_car_outlined,'ride',onRide,featured:true)),
            const SizedBox(height:8),
            SizedBox(height:112+extra,child:Row(children:[
              Expanded(child:tile(t('وجبات','Repas','Food'),t('مطاعمك المفضلة','Vos restaurants','Your restaurants'),Icons.restaurant_outlined,'food',onFood)),
              const SizedBox(width:8),
              Expanded(child:tile(t('طرود','Colis','Parcel'),t('إرسال واستلام','Envoyer et recevoir','Send and receive'),Icons.inventory_2_outlined,'parcel',onParcel)),
            ])),
            const SizedBox(height:8),
            if(constraints.maxWidth<325||scale>1.4)
              Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                SizedBox(height:100+extra,child:tile(t('بين الولايات','Interwilaya','Intercity'),'',Icons.airport_shuttle_outlined,'interwilaya',onIntercity)),
                const SizedBox(height:8),
                SizedBox(height:100+extra,child:tile(t('مشتريات','Courses','Errands'),'',Icons.shopping_basket_outlined,'errands',onErrands)),
                const SizedBox(height:8),
                SizedBox(height:100+extra,child:tile(t('حجز موعد','Réserver','Reserve'),'',Icons.event_available_outlined,'reserve',onReserve)),
              ])
            else SizedBox(height:105+extra,child:Row(children:[
              Expanded(child:tile(t('بين الولايات','Interwilaya','Intercity'),'',Icons.airport_shuttle_outlined,'interwilaya',onIntercity,compact:true)),
              const SizedBox(width:8),Expanded(child:tile(t('مشتريات','Courses','Errands'),'',Icons.shopping_basket_outlined,'errands',onErrands,compact:true)),
              const SizedBox(width:8),Expanded(child:tile(t('حجز موعد','Réserver','Reserve'),'',Icons.event_available_outlined,'reserve',onReserve,compact:true)),
            ])),
            const SizedBox(height:18),
            Text(t('الأماكن المحفوظة','Lieux enregistrés','Saved places'),style:const TextStyle(fontSize:20,fontWeight:FontWeight.w800)),
            const SizedBox(height:8),
            if(constraints.maxWidth<325||scale>1.5)...[
              _place('home',t('المنزل','Maison','Home'),homeLabel,Icons.home_outlined,onHome),
              const SizedBox(height:8),_place('work',t('العمل','Travail','Work'),workLabel,Icons.work_outline,onWork),
            ]else Row(children:[Expanded(child:_place('home',t('المنزل','Maison','Home'),homeLabel,Icons.home_outlined,onHome)),
              const SizedBox(width:8),Expanded(child:_place('work',t('العمل','Travail','Work'),workLabel,Icons.work_outline,onWork))]),
          ]))),
      );
    }),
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
