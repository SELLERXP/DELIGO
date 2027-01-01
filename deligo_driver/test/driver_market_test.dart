import 'package:deligo_driver/driver_market_home.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

void main() {
  test(
    'vehicle compatibility is descriptive and rejects unsupported combinations',
    () {
      expect(marketVehicleCompatible(null, 'ride'), isFalse);
      expect(marketVehicleCompatible('car', 'ride'), isTrue);
      expect(marketVehicleCompatible('minibus', 'intercity'), isTrue);
      expect(marketVehicleCompatible('bicycle', 'ride'), isFalse);
      expect(marketVehicleCompatible('bicycle', 'food'), isTrue);
      expect(marketVehicleCompatible('heavy_truck', 'parcel'), isTrue);
      expect(marketVehicleCompatible('heavy_truck', 'food'), isFalse);
      expect(marketVehicleCompatible('car', 'unknown'), isFalse);
    },
  );
  testWidgets(
    'market services remain actionable and online control uses the real callback',
    (tester) async {
      tester.view.physicalSize = const Size(360, 660);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final language in [0, 1, 2]) {
        var action = '';
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: language == 0
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: Scaffold(
                body: DriverMarketHome(
                  key: ValueKey(language),
                  language: language,
                  available: false,
                  busy: false,
                  onAvailability: () => action = 'availability',
                  onVehicle: () => action = 'vehicle',
                  onServices: () => action = 'services',
                  onErrands: () => action = 'errands',
                  onRequests: () => action = 'requests',
                  fetchEligibility: (name) async =>
                      name == 'deligo_vehicle_self'
                      ? {'allowed': true, 'vehicle_code': 'car'}
                      : {
                          'enabled': true,
                          'allowed': true,
                          'services': [
                            {
                              'code': 'errands',
                              'enabled': true,
                              'opted_in': true,
                              'approved': true,
                            },
                          ],
                        },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final ride = find.text(['تنقل', 'Course', 'Ride'][language]);
        await tester.ensureVisible(ride);
        await tester.tap(ride);
        expect(action, 'vehicle');
        await tester.tap(
          find.byKey(const ValueKey('driver-market-availability')),
        );
        expect(action, 'availability');
        expect(tester.takeException(), isNull);
      }
    },
  );
}
