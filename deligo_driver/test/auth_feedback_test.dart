import 'package:flutter_test/flutter_test.dart';
import '../lib/auth_feedback.dart';

void main(){
  test('rate limit is actionable',(){
    expect(deligoAuthFeedback(2,code:'over_email_send_rate_limit',statusCode:'429'),contains('Too many attempts'));
  });
  test('SMTP failure is actionable without exposing raw message',(){
    final result=deligoAuthFeedback(2,code:'unexpected_failure',statusCode:'500',message:'Error sending confirmation email: PRIVATE_VALUE');
    expect(result,contains('Could not send the verification email'));
    expect(result,isNot(contains('PRIVATE_VALUE')));
  });
  test('server rejection does not disclose raw account details',(){
    final result=deligoAuthFeedback(2,code:'user_already_exists',statusCode:'422',message:'personal@example.com');
    expect(result,isNot(contains('personal@example.com')));
    expect(result,isNot(contains('user_already_exists')));
  });
}
