import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_driver/main.dart';

void main() {
  testWidgets('missing configuration is explained without using privileged keys', (tester) async {
    await tester.pumpWidget(const DriverSetupError());
    expect(find.textContaining('تعذر إعداد Supabase'), findsOneWidget);
  });
}
