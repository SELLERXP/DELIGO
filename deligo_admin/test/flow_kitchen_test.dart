import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_admin/kitchen_board.dart';

void main(){
  testWidgets('mobile kitchen cannot advance an order when actions are unavailable', (tester) async {
    tester.view.physicalSize=const Size(360,800);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:SingleChildScrollView(child:KitchenBoard(
      language:2, orders:[{'id':'new','status':'submitted','total_dzd':500,'items':[{'name':'Meal','qty':1}]}],
      statusText:(_)=>'New order',onAdvance:null,onDetails:(_){},
    )))));
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Accept order')).onPressed,isNull);
    expect(tester.takeException(),isNull);
  });
}
