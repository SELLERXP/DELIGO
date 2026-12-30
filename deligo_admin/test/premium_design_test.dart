import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/deligo_design.dart';

void main(){
  double contrast(Color a,Color b){
    final x=a.computeLuminance(),y=b.computeLuminance();
    return ((x>y?x:y)+.05)/((x<y?x:y)+.05);
  }
  test('primary button and brand text contrast meet normal-text AA',(){
    expect(contrast(deligoEmerald,deligoMidnight),greaterThanOrEqualTo(4.5));
    expect(contrast(deligoInk,deligoPaper),greaterThanOrEqualTo(4.5));
    expect(contrast(deligoMuted,deligoPaper),greaterThanOrEqualTo(4.5));
    expect(contrast(Colors.white,deligoGreen),greaterThanOrEqualTo(4.5));
  });
  testWidgets('brand title fits a narrow viewport in LTR and RTL',(tester)async{
    for(final direction in [TextDirection.ltr,TextDirection.rtl]){
      await tester.pumpWidget(MaterialApp(theme:deligoTheme(),home:Directionality(textDirection:direction,
        child:const Scaffold(body:Center(child:SizedBox(width:180,child:DeligoBrandTitle(driver:true)))))));
      expect(find.text('Deligo'),findsOneWidget);
      expect(tester.takeException(),isNull);
    }
  });
  test('dark theme tokens resolve for future audited screens',(){
    expect(deligoTheme(brightness:Brightness.dark).brightness,Brightness.dark);
  });
}
