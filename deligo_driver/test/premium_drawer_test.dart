import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/deligo_design.dart';
import '../lib/deligo_premium.dart';
void main(){
  testWidgets('menu opens and routes a real action in both directions',(tester)async{
    var selected=0;
    for(final direction in [TextDirection.rtl,TextDirection.ltr]){
      await tester.pumpWidget(MaterialApp(theme:deligoTheme(),home:Directionality(textDirection:direction,
        child:Scaffold(appBar:AppBar(title:const DeligoBrandTitle()),drawer:DeligoPremiumDrawer(language:direction==TextDirection.rtl?0:2,children:[
          DeligoMenuItem(icon:Icons.history_rounded,title:'Trips',onTap:(){selected++;}),
        ])))));
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trips'));
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
    expect(selected,2);
  });
}
