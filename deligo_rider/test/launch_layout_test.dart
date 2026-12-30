import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_rider/ride_map.dart';
import 'package:deligo_rider/map_appearance.dart';
import 'package:flutter_map/flutter_map.dart';

void main(){
  testWidgets('immersive map appears before the service section in RTL and LTR',(tester)async{
    tester.view.physicalSize=const Size(360,780);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for(final language in [0,1,2]){
      await tester.pumpWidget(MaterialApp(home:Directionality(
        textDirection:language==0?TextDirection.rtl:TextDirection.ltr,
        child:Scaffold(body:DeligoMapLoaderScope(
          loader:(_)async=>const DeligoLoadedMapLayer(layer:ColoredBox(color:Colors.grey)),
          child:SingleChildScrollView(child:RideMap(
            key:ValueKey(language),language:language,immersive:true,
            header:const Text('Brand'),services:const Text('Service cards'),
            apiKey:'',title:'Map',instructions:'Select points',missingKey:'No key',
            pickupLabel:'Pickup',destinationLabel:'Destination',clearLabel:'Clear',
            tileError:'Map error',pickup:null,destination:null,routeSegments:const [],
            onPointSelected:(_,point){},onClear:(){},
          )),
        )),
      )));
      await tester.pump();
      expect(find.byType(FlutterMap),findsOneWidget);
      expect(find.text('Service cards'),findsOneWidget);
      expect(tester.getTopLeft(find.byType(FlutterMap)).dy,lessThan(tester.getTopLeft(find.text('Service cards')).dy));
      expect(tester.takeException(),isNull);
    }
  });
}
