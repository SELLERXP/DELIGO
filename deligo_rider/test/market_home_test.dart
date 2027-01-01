import 'package:deligo_rider/market_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  testWidgets('market home exposes six services and delegates navigation in RTL and LTR',(tester)async{
    tester.view.physicalSize=const Size(360,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for(final language in [0,1,2]){
      var selected='';
      await tester.pumpWidget(MaterialApp(home:Directionality(
        textDirection:language==0?TextDirection.rtl:TextDirection.ltr,
        child:Scaffold(body:RiderMarketHome(language:language,
          onRide:()=>selected='ride',onFood:()=>selected='food',
          onParcel:()=>selected='parcel',onIntercity:()=>selected='intercity',
          onErrands:()=>selected='errands',onReserve:()=>selected='reserve',
          onAll:()=>selected='all',onHome:()=>selected='home',onWork:()=>selected='work',
          homeLabel:'Saved A',workLabel:'Saved B')),
      )));
      await tester.pumpAndSettle();
      expect(find.byType(MarketTile),findsNWidgets(6));
      expect(find.byKey(const ValueKey('market-skyline')),findsOneWidget);
      final tiles=tester.widgetList<MarketTile>(find.byType(MarketTile)).toList();
      expect(tiles.map((tile)=>tile.asset),['ride','food','parcel','interwilaya','errands','reserve']);
      await tester.ensureVisible(find.byKey(const ValueKey('market-skyline')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('market-skyline')));
      expect(selected,'ride');
      final parcel=find.text(marketText(language,'طرود','Colis','Parcel'));
      await tester.ensureVisible(parcel);
      await tester.pumpAndSettle();
      await tester.tap(parcel);
      expect(selected,'parcel');
      final home=find.byKey(const ValueKey('saved-place-home'));
      await tester.ensureVisible(home);
      await tester.pumpAndSettle();
      await tester.tap(home);
      expect(selected,'home');
      expect(tester.takeException(),isNull);
    }
  });
}
