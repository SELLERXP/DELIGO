import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_rider/market_home.dart';

void main() {
  testWidgets('Flow uses a featured ride, two secondary services, and three compact services', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? tapped;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: RiderMarketHome(
      language: 2, onRide: () => tapped = 'ride', onFood: () => tapped = 'food',
      onParcel: () => tapped = 'parcel', onIntercity: () => tapped = 'intercity',
      onErrands: null, onReserve: () => tapped = 'reserve', onAll: () {},
      onHome: () {}, onWork: () {},
    ))));
    await tester.pumpAndSettle();
    final tiles = tester.widgetList<MarketTile>(find.byType(MarketTile)).toList();
    expect(tiles.where((t) => t.featured).single.asset, 'ride');
    expect(tiles.where((t) => t.compact).length, 3);
    expect(tiles.singleWhere((t) => t.asset == 'errands').onTap, isNull);
    final food = find.text('Food');
    await tester.ensureVisible(food);
    await tester.tap(food);
    expect(tapped, 'food');
    expect(tester.takeException(), isNull);
  });
}
