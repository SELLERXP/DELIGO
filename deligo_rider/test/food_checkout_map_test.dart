import 'package:deligo_rider/food_catalog.dart';
import 'package:deligo_rider/map_appearance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _location = LatLng(36.75, 3.05);
Map<String,dynamic> _restaurant({required bool open}) => {
  'id':'test-store','name':'Test restaurant','address_label':'Test address',
  'latitude':_location.latitude,'longitude':_location.longitude,
  'accepting_orders':true,'hours_open':open,
  'menu':[
    {'id':'test-meal','name':'Test dish','description':'','price_dzd':400,'available':true},
  ],
};
Future<void> _mount(WidgetTester tester,{required bool open,Map<String,int> qty=const {}}) async {
  tester.view.physicalSize=const Size(400,900);
  tester.view.devicePixelRatio=1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(DeligoMapLoaderScope(
    loader:(_) async => const DeligoLoadedMapLayer(layer:ColoredBox(color:Colors.grey)),
    child:MaterialApp(home:FoodCheckout(language:2,restaurant:_restaurant(open:open),
      ordering:open,initialQty:qty)),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds:300));
}
void main(){
  test('closed restaurants cannot order even if hours are open',(){
    expect(foodStoreIsOpen({'accepting_orders':false,'hours_open':true}),isFalse);
    expect(foodStoreIsOpen({'accepting_orders':true,'hours_open':true}),isTrue);
    expect(foodStoreIsOpen({'accepting_orders':true}),isFalse);
  });
  test('restaurant coordinates must be valid and are never invented',(){
    expect(foodRestaurantPoint(_restaurant(open:true)),_location);
    expect(foodRestaurantPoint({'latitude':null,'longitude':3}),isNull);
    expect(foodRestaurantPoint({'latitude':0,'longitude':0}),isNull);
  });
  testWidgets('closed restaurant still has its actual map and a disabled visible order action',(tester) async {
    await _mount(tester,open:false);
    final map=tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.initialCenter,_location);
    final markers=tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers;
    expect(markers.single.point,_location);
    expect(find.text('Ordering unavailable'),findsOneWidget);
    final action=tester.widget<FilledButton>(find.byKey(const ValueKey('food-checkout-action')));
    expect(action.onPressed,isNull);
    expect(find.text('Restaurant closed by schedule'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('open restaurant exposes delivery selection before server price calculation',(tester) async {
    await _mount(tester,open:true,qty:{'test-meal':1});
    expect(find.text('Choose delivery location'),findsOneWidget);
    final map=find.byType(FlutterMap);
    expect(map,findsOneWidget);
    await tester.ensureVisible(map);
    await tester.pumpAndSettle();
    expect(map.hitTestable(),findsOneWidget);
    final controller=tester.widget<FlutterMap>(map).mapController!;
    controller.move(const LatLng(36.751,3.051),15);
    await tester.pumpAndSettle();
    final select=find.byKey(const ValueKey('food-map-center-action'));
    await tester.ensureVisible(select);
    await tester.pumpAndSettle();
    await tester.tap(select);
    await tester.pumpAndSettle();
    expect(find.text('Calculate delivery price'),findsOneWidget);
    final markers=tester.widget<MarkerLayer>(find.byType(MarkerLayer)).markers;
    expect(markers.length,2);
    expect(markers.first.point,_location);
    expect(tester.takeException(),isNull);
  });
}
