import 'package:deligo_partner/main.dart' as partner;
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('independent partner app never opens without public config', (
    tester,
  ) async {
    await partner.main();
    await tester.pumpAndSettle();
    expect(
      find.text('Deligo Partner: dev-config.json is required.'),
      findsOneWidget,
    );
  });
}
