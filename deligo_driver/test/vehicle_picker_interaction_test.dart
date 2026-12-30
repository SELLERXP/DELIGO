import 'package:deligo_driver/deligo_vehicles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('vehicle backend errors distinguish missing RPC and authorization', () {
    expect(vehicleBackendMessage(2, 'PGRST202'), contains('missing'));
    expect(vehicleBackendMessage(2, '42501'), contains('not authorized'));
  });

  for (final language in [0, 2]) {
    testWidgets('vehicle selection and cancellation work in language $language', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? selected;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Directionality(
        textDirection: language == 0 ? TextDirection.rtl : TextDirection.ltr,
        child: StatefulBuilder(builder: (context, setState) => DeligoVehiclePicker(
          language: language, value: selected,
          onChanged: (value) => setState(() => selected = value),
        )),
      ))));
      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('vehicle-option-bicycle')));
      await tester.pumpAndSettle();
      expect(selected, 'bicycle');
      expect(find.text(vehicleName(language, 'bicycle')), findsOneWidget);
      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      expect(selected, 'bicycle');
      expect(tester.takeException(), isNull);
    });
  }
}
