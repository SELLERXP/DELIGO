import 'package:deligo_admin/deligo_design.dart';
import 'package:deligo_admin/kitchen_board.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String,dynamic> order(String id,String status,{String? delivery,String? created})=>{
  'id':id,'status':status,'delivery_state':delivery,'created_at':created,'total_dzd':1450,
  'items':[{'qty':2,'name':'شاورما دجاج','addons':[]}],
};

void main(){
  test('lanes keep only active orders, oldest new order first',(){
    final lanes=KitchenBoard.lanes([
      order('b','submitted',created:'2026-01-01T10:05:00Z'),
      order('a','submitted',created:'2026-01-01T10:00:00Z'),
      order('c','preparing'),
      order('d','ready',delivery:'test_arrived'),
      order('e','ready',delivery:'test_completed'),
    ]);
    expect(lanes[0].map((o)=>o['id']),['a','b']);
    expect(lanes[1].single['id'],'c');
    expect(lanes[2].single['id'],'d');
  });

  for(final width in [360.0,1280.0]){
    testWidgets('accepting calls the existing transition at width $width',(tester) async {
      tester.view.physicalSize=Size(width,900);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.reset);
      String? sent;
      await tester.pumpWidget(MaterialApp(theme:deligoTheme(),home:Scaffold(body:SingleChildScrollView(
        child:KitchenBoard(language:2,orders:[order('abc','submitted')],statusText:(_)=>'New',
          onAdvance:(o,target,confirm,label)async{sent=target;},onDetails:(_){})))));
      await tester.tap(find.text('Accept order'));
      expect(sent,'accepted');
      expect(tester.takeException(),isNull);
    });
  }
}
