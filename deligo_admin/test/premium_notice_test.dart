import 'package:flutter_test/flutter_test.dart';
import '../lib/notification_bell.dart';
void main(){
  test('additional service notification is accepted without customer details',(){
    final notice=DeligoNotice.fromJson({'id':'notice','event_type':'new_offer','created_at':'2026-01-01T00:00:00Z','service_kind':'special','request_id':'job'});
    expect(notice.special,isTrue);
    expect(notice.title(2,'driver'),'New service request');
  });
  test('unknown notice service is still rejected',(){
    expect(()=>DeligoNotice.fromJson({'id':'notice','event_type':'new_offer','created_at':'2026-01-01T00:00:00Z','service_kind':'arbitrary','request_id':'job'}),throwsFormatException);
  });
}
