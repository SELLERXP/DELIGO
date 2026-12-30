import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_admin/admin_menu_scroll.dart';

void main() {
  testWidgets('manager menu scrolls with independent up/down buttons', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          height: 300,
          width: 244,
          child: DeligoAdminMenuScroll(
            language: 0,
            items: List.generate(20, (i) => SizedBox(height: 64, child: Text('Page $i'))),
          ),
        ),
      ),
    ));
    final bar = tester.widget<Scrollbar>(find.byType(Scrollbar));
    expect(bar.controller!.offset, 0);
    expect(bar.thumbVisibility, true);
    expect(bar.interactive, true);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();
    expect(bar.controller!.offset, greaterThan(0));
    await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded));
    await tester.pumpAndSettle();
    expect(bar.controller!.offset, 0);
    expect(tester.takeException(), isNull);
  });
}
