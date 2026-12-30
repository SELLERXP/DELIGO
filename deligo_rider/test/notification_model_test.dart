import 'package:flutter_test/flutter_test.dart';
import '../lib/notification_bell.dart';

void main(){
  test('Parcel and ride event titles are localized and read status persists',(){
    final row=<String,Object?>{
      'id':'notice-id',
      'event_type':'completed',
      'service_kind':'parcel',
      'request_id':'request-id',
      'created_at':'2026-12-21T00:00:00Z',
      'read_at':null,
    };
    final n=DeligoNotice.fromJson(row);
    expect(n.unread,true);
    expect(n.title(2,'rider'),'Parcel delivered (test)');
    final r=DeligoNotice.fromJson({...row,'service_kind':'ride','read_at':'2026-12-21T00:01:00Z'});
    expect(r.unread,false);
    expect(r.title(2,'rider'),'Test ride completed');
    expect(()=>DeligoNotice.fromJson({...row,'service_kind':'unknown'}),throwsFormatException);
  });
  test('Account events have no request metadata',(){
    final n=DeligoNotice.fromJson({'id':'1','event_type':'account_approved',
      'created_at':'2026-12-21T00:00:00Z'});
    expect(n.requestId,isNull);
    expect(n.title(0,'driver'),'تم اعتماد حسابك');
  });
}
