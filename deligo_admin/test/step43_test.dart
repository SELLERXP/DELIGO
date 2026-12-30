import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_admin/admin_navigation.dart';
import 'package:deligo_admin/partner_workspace.dart';
void main(){
  test('normalizes Arabic and Persian digits without altering Latin prices',(){
    expect(partnerNormalizeDigits('٦٥٠'),'650');
    expect(partnerNormalizeDigits('۱۲۳'),'123');
    expect(partnerNormalizeDigits(' 900 '),'900');
  });
  testWidgets('admin restaurant navigation remains reachable by search',(tester)async{
    String? opened;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:DeligoAdminNavigation(language:0,items:[
      DeligoAdminNavItem(id:'overview',label:'نظرة عامة',icon:Icons.dashboard,selected:true,onTap:()=>opened='overview'),
      DeligoAdminNavItem(id:'partners',label:'المطاعم',icon:Icons.storefront,selected:false,onTap:()=>opened='partners'),
      DeligoAdminNavItem(id:'fleet',label:'المركبات',icon:Icons.directions_car,selected:false,onTap:()=>opened='fleet'),
      DeligoAdminNavItem(id:'unknown',label:'قسم آخر',icon:Icons.settings,selected:false,onTap:()=>opened='unknown'),
    ]))));
    await tester.enterText(find.byType(TextField),'partners');
    await tester.pump();
    expect(find.text('نظرة عامة'),findsNothing);
    await tester.tap(find.text('المطاعم'));
    expect(opened,'partners');
    await tester.enterText(find.byType(TextField),'unknown');
    await tester.pump();
    await tester.tap(find.text('قسم آخر'));
    expect(opened,'unknown');
  });
}
