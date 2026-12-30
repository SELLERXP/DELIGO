import 'package:deligo_rider/main.dart';
import 'package:deligo_rider/map_appearance.dart';
import 'package:deligo_rider/ride_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<DeligoLoadedMapLayer> _bookingMapLoader(bool bright) async =>
    const DeligoLoadedMapLayer(layer: ColoredBox(color: Color(0xFFE7EFEA)));

void main() {
  testWidgets('Deligo opens and requires trip addresses', (tester) async {
    await tester.pumpWidget(DeligoMapLoaderScope(
      loader: _bookingMapLoader,
      child: const DeligoApp(geoapifyKey: ''),
    ));
    expect(find.text('Deligo'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'معاينة الرحلة');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('يرجى إدخال المكان'), findsNWidgets(2));
  });

  testWidgets('Deligo previews a ride and changes language', (tester) async {
    await tester.pumpWidget(DeligoMapLoaderScope(
      loader: _bookingMapLoader,
      child: const DeligoApp(geoapifyKey: ''),
    ));
    await tester.tap(find.byTooltip('اللغة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Where to today?'), findsOneWidget);

    // Address text is read-only since step 19B: a valid selection must have coordinates.
    // Exercise the real map/search callbacks without remote tile or geocoding requests.
    final mapFinder = find.byType(RideMap);
    expect(mapFinder, findsOneWidget);
    final map = tester.widget<RideMap>(mapFinder);
    expect(map.onAddressResolved, isNotNull);
    const pickupPoint = LatLng(35.700000, -0.620000);
    const destinationPoint = LatLng(35.720000, -0.600000);
    map.onPointSelected(RidePoint.pickup, pickupPoint);
    map.onAddressResolved!(RidePoint.pickup, pickupPoint, 'Place 1');
    await tester.pumpAndSettle();
    final updatedMap = tester.widget<RideMap>(mapFinder);
    updatedMap.onPointSelected(RidePoint.destination, destinationPoint);
    updatedMap.onAddressResolved!(RidePoint.destination, destinationPoint, 'Place 2');
    await tester.pumpAndSettle();
    final selectedMap = tester.widget<RideMap>(mapFinder);
    expect(selectedMap.pickup, pickupPoint);
    expect(selectedMap.destination, destinationPoint);
    final button = find.widgetWithText(FilledButton, 'Preview ride');
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Place 1')), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Place 2')), findsOneWidget);
  });
}
