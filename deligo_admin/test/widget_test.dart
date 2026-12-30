import 'package:deligo_admin/admin_api.dart';
import 'package:deligo_admin/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String,dynamic> fixture() => {
  'approved':true,
  'stats':{
    'riders_total':1,'riders_enabled':1,'drivers_total':1,'drivers_enabled':1,
    'drivers_available':1,'rides_total':2,'waiting':0,'active':0,'completed':1,
    'cancelled':1,'ended_early':0,'completed_test_fare_dzd':250,
  },
  'riders':[{'id':'rider-id','display_name':'Test rider','enabled':true,
    'confirmed':true,'created_at':'2026-12-20T10:00:00Z','ride_count':2}],
  'drivers':[{'id':'driver-id','display_name':'Test driver','enabled':true,
    'confirmed':true,'created_at':'2026-12-20T10:00:00Z','available':true,'active':false}],
  'audit':[{'id':'audit-id','admin_id':'admin-id','target_id':'driver-id','target_role':'driver',
    'action':'disabled','created_at':'2026-12-20T11:00:00Z'}],
  'rides':[{'id':'ride-id','rider_id':'rider-id','driver_id':'driver-id',
    'distance_m':3000,'duration_s':300,'fare_dzd':250,'created_at':'2026-12-20T11:00:00Z',
    'state':'test_cancelled','closed_by':'rider','close_reason':'waiting'}],
};

void main() {
  test('unapproved response ignores any unexpected private payload',(){
    final s=AdminSnapshot.fromJson({...fixture(),'approved':false});
    expect(s.approved,isFalse);
    expect(s.stats,isNull);
    expect(s.riders,isEmpty);
    expect(s.drivers,isEmpty);
    expect(s.rides,isEmpty);
    expect(s.audit,isEmpty);
  });
  test('approved response parses counts and cancellation without coordinates',(){
    final s=AdminSnapshot.fromJson(fixture());
    expect(s.approved,isTrue);
    expect(s.stats!['rides_total'],2);
    expect(s.rides.single.state,AdminRideState.cancelled);
    expect(s.rides.single.closeReason,'waiting');
    expect(s.drivers.single.available,isTrue);
    expect(s.audit.single.action,'disabled');
  });
  test('unexpected server state fails closed',(){
    expect(()=>AdminSnapshot.fromJson({'approved':true,'stats':{}}),throwsFormatException);
    expect(()=>AdminRideState.parse('real_trip'),throwsFormatException);
  });
  testWidgets('non-admin cannot see dashboard', (tester) async {
    await tester.pumpWidget(MaterialApp(home:AdminHome(language:2,onLanguage:(_){},
      loadSnapshot:()async=>const AdminSnapshot(approved:false))));
    await tester.pumpAndSettle();
    expect(find.text('Admin access not approved'),findsOneWidget);
    expect(find.text('Test requests'),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('approved account sees overview, revocation removes data', (tester) async {
    var approved=true;
    await tester.pumpWidget(MaterialApp(home:AdminHome(language:2,onLanguage:(_){},
      loadSnapshot:()async=>AdminSnapshot.fromJson({...fixture(),'approved':approved}))));
    await tester.pumpAndSettle();
    expect(find.text('Overview'),findsWidgets);
    expect(find.text('Test requests'),findsOneWidget);
    approved=false;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Admin access not approved'),findsOneWidget);
    expect(find.text('Test requests'),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('unknown audit actions fail closed',(){
    expect(()=>AdminAuditEntry.fromJson({
      'id':'x','admin_id':'a','target_id':'b','target_role':'admin','action':'approved',
      'created_at':'2026-12-20T11:00:00Z',
    }),throwsFormatException);
  });
  testWidgets('disable needs confirmation and refreshes approved state',(tester) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1440, 1000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var enabled=true;
    var calls=0;
    await tester.pumpWidget(MaterialApp(home:AdminHome(language:2,onLanguage:(_){},
      loadSnapshot:()async{
        final data=fixture();
        (data['drivers'] as List).single['enabled']=enabled;
        return AdminSnapshot.fromJson(data);
      },manageAccount:(id,role,action)async{
        expect(id,'driver-id');expect(role,'driver');expect(action,'disable');
        calls++;
        enabled=false;
        return 'disabled';
      })));
    await tester.pumpAndSettle();
    final drivers = find.widgetWithText(ListTile, 'Drivers');
    expect(drivers, findsOneWidget);
    await tester.ensureVisible(drivers);
    await tester.pumpAndSettle();
    expect(drivers.hitTestable(), findsOneWidget);
    await tester.tap(drivers);
    await tester.pumpAndSettle();
    expect(find.text('Test driver'), findsOneWidget);
    final disable = find.widgetWithText(OutlinedButton, 'Disable');
    expect(disable, findsOneWidget);
    await tester.ensureVisible(disable);
    await tester.pumpAndSettle();
    expect(disable.hitTestable(), findsOneWidget);
    await tester.tap(disable);
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Disable test access?'), findsOneWidget);
    final confirm = find.widgetWithText(FilledButton, 'Confirm');
    expect(confirm, findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(calls,1);
    expect(find.widgetWithText(OutlinedButton, 'Enable'),findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
