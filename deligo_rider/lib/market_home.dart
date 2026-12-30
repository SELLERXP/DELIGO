import 'package:flutter/material.dart';
import 'deligo_design.dart';

String marketText(int l,String a,String f,String e)=>l==0?a:l==1?f:e;

class MarketTile extends StatelessWidget{
  const MarketTile({super.key,required this.label,required this.icon,this.asset,required this.onTap});
  final String label;
  final String? asset;
  final IconData icon;
  final VoidCallback? onTap;
  @override Widget build(BuildContext context)=>Material(
    color:Colors.white,borderRadius:BorderRadius.circular(20),
    child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(20),child:Padding(
      padding:const EdgeInsets.fromLTRB(8,8,8,12),child:Column(children:[
        Expanded(child:asset!=null?Image.asset('assets/deligo_launch/$asset.png',fit:BoxFit.contain,
          errorBuilder:(_,error,stack)=>Icon(icon,color:deligoGreen,size:52)):
          Center(child:Container(width:80,height:70,decoration:BoxDecoration(
            color:const Color(0xFFD5F9EE),borderRadius:BorderRadius.circular(22)),
            child:Icon(icon,size:44,color:deligoGreen)))),
        const SizedBox(height:4),
        Text(label,textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis,
          style:const TextStyle(fontSize:17,height:1.1,fontWeight:FontWeight.w800,color:deligoInk)),
      ]))),
  );
}

class RiderMarketHome extends StatelessWidget{
  const RiderMarketHome({super.key,required this.language,required this.onRide,
    required this.onFood,required this.onParcel,required this.onIntercity,
    required this.onErrands,required this.onReserve,required this.onAll,
    required this.onHome,required this.onWork,this.homeLabel,this.workLabel});
  final int language;
  final VoidCallback? onRide,onFood,onParcel,onIntercity,onErrands,onReserve,onAll,onHome,onWork;
  final String? homeLabel,workLabel;
  String t(String a,String f,String e)=>marketText(language,a,f,e);
  Widget _place(String id,String title,String? value,IconData icon,VoidCallback? onTap)=>Expanded(
    child:Material(color:Colors.white,borderRadius:BorderRadius.circular(16),
      child:InkWell(key:ValueKey('saved-place-$id'),onTap:onTap,borderRadius:BorderRadius.circular(16),child:Padding(
        padding:const EdgeInsets.all(12),child:Row(children:[
          Icon(icon,size:22,color:deligoGreen),const SizedBox(width:8),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(title,style:const TextStyle(fontWeight:FontWeight.w800),maxLines:1,overflow:TextOverflow.ellipsis),
            Text(value??t('إضافة مكان','Ajouter','Add place'),maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(fontSize:11,color:deligoMuted)),
          ])),const Icon(Icons.chevron_right,size:16),
        ])))));
  @override Widget build(BuildContext context)=>ListView(padding:const EdgeInsets.fromLTRB(14,8,14,22),children:[
    Container(padding:const EdgeInsets.fromLTRB(18,20,18,16),
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(23),
        gradient:const LinearGradient(colors:[Color(0xFFBFEAFF),Color(0xFFE5FAF2)],begin:Alignment.topLeft,end:Alignment.bottomRight)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Text(t('وين رايح اليوم؟','Où allez-vous ?','Where to?'),
            style:const TextStyle(color:deligoInk,fontSize:25,fontWeight:FontWeight.w800,height:1.1))),
          const SizedBox(width:6),Image.asset('assets/deligo_launch/ride.png',width:104,height:76,fit:BoxFit.contain,
            errorBuilder:(_,error,stack)=>const Icon(Icons.directions_car,color:deligoGreen,size:48)),
        ]),
        const SizedBox(height:10),
        FilledButton(onPressed:onRide,child:Row(children:[
          const Icon(Icons.search_rounded),const SizedBox(width:9),Expanded(child:Text(t('ابحث عن عنوان','Rechercher une adresse','Search an address'))),
          const Icon(Icons.arrow_forward_rounded),
        ])),
      ])),
    const SizedBox(height:16),
    Row(children:[Expanded(child:Text(t('خدماتنا','Services','Services'),style:const TextStyle(fontSize:26,fontWeight:FontWeight.w800,color:deligoInk))),
      TextButton(onPressed:onAll,child:Text(t('عرض الكل','Tout voir','See all')))]),
    GridView.count(crossAxisCount:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),
      crossAxisSpacing:10,mainAxisSpacing:10,childAspectRatio:1.28,children:[
        MarketTile(label:t('تنقل','Course','Ride'),icon:Icons.directions_car_outlined,asset:'ride',onTap:onRide),
        MarketTile(label:t('وجبات','Repas','Food'),icon:Icons.restaurant_outlined,asset:'food',onTap:onFood),
        MarketTile(label:t('طرود','Colis','Parcel'),icon:Icons.inventory_2_outlined,asset:'parcel',onTap:onParcel),
        MarketTile(label:t('بين الولايات','Interwilaya','Intercity'),icon:Icons.airport_shuttle_outlined,asset:'interwilaya',onTap:onIntercity),
        MarketTile(label:t('مشتريات','Courses','Errands'),icon:Icons.shopping_basket_outlined,onTap:onErrands),
        MarketTile(label:t('حجز موعد','Réserver','Reserve'),icon:Icons.event_available_outlined,onTap:onReserve),
      ]),
    const SizedBox(height:20),Text(t('الأماكن المحفوظة','Lieux enregistrés','Saved places'),
      style:const TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:deligoInk)),
    const SizedBox(height:10),Row(children:[
      _place('home',t('المنزل','Maison','Home'),homeLabel,Icons.home_outlined,onHome),
      const SizedBox(width:10),_place('work',t('العمل','Travail','Work'),workLabel,Icons.work_outline,onWork),
    ]),
  ]);
}

class MarketNavCell extends StatelessWidget{
  const MarketNavCell({super.key,required this.label,required this.icon,required this.active,required this.onTap});
  final String label;final IconData icon;final bool active;final VoidCallback? onTap;
  @override Widget build(BuildContext context)=>InkWell(onTap:onTap,child:SizedBox(height:66,child:Column(
    mainAxisAlignment:MainAxisAlignment.center,children:[
      Icon(icon,color:active?deligoGreen:deligoInk,size:25),
      const SizedBox(height:5),Text(label,maxLines:1,overflow:TextOverflow.ellipsis,
        style:TextStyle(fontSize:11,color:active?deligoGreen:deligoInk,fontWeight:active?FontWeight.w800:FontWeight.w500)),
      const SizedBox(height:5),Container(width:38,height:3,decoration:BoxDecoration(
        color:active?deligoGreen:Colors.transparent,borderRadius:BorderRadius.circular(2))),
    ])));
}
