import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/map_appearance.dart';

void main() {
  test('all selectable maps have valid public URLs',() {
    for(final style in DeligoMapStyle.values){
      final u=Uri.parse(deligoMapStyleUrl(style:style));
      expect(u.host,'tiles.openfreemap.org');
      expect(u.path,'/styles/${style.name}');
      expect(u.query,isEmpty);
      for(final language in [0,1,2])expect(deligoMapStyleName(style,language),isNotEmpty);
    }
  });
  test('default map is a public OpenFreeMap Liberty style', () {
    final url = Uri.parse(deligoMapStyleUrl());
    expect(url.scheme, 'https');
    expect(url.host, 'tiles.openfreemap.org');
    expect(url.path, '/styles/liberty');
    expect(url.query, isEmpty);
  });
  test('second vector style is also keyless', () {
    expect(deligoMapStyleUrl(bright: true),
      'https://tiles.openfreemap.org/styles/bright');
  });
  test('error label only exposes a safe category or HTTP code', () {
    expect(deligoMapLoadCode(Exception('HTTP status code: 403 from url?key=secret')),
      'HTTP 403');
    expect(deligoMapLoadCode(Exception('key=secret')), 'STYLE LOAD');
  });
  testWidgets('offline map wait settles and reports a bounded timeout', (tester) async {
    final pending = Completer<DeligoLoadedMapLayer>();
    var errors = 0;
    var disposed = 0;
    String? diagnostic;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DeligoMapLoaderScope(
      loader: (_) => pending.future,
      child: deligoTileLayer(geoapifyKey: '', packageName: 'test',
        onError: () => errors++, onDiagnostic: (code) => diagnostic = code),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('OpenFreeMap • …'), findsOneWidget);
    expect(errors, 0);
    await tester.pump(const Duration(seconds: 30));
    expect(find.text('OpenFreeMap • TIMEOUT'), findsOneWidget);
    expect(errors, 1);
    expect(diagnostic, 'TIMEOUT');
    pending.complete(DeligoLoadedMapLayer(
      layer: const SizedBox(key: ValueKey('late-style')), dispose: () => disposed++));
    await tester.pump();
    expect(disposed, 1);
    expect(find.byKey(const ValueKey('late-style')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('successful map loader displays layer and releases resources', (tester) async {
    var disposed = 0;
    var errors = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DeligoMapLoaderScope(
      loader: (_) async => DeligoLoadedMapLayer(
        layer: const SizedBox(key: ValueKey('test-vector-style')),
        dispose: () => disposed++,
      ),
      child: deligoTileLayer(geoapifyKey: '', packageName: 'test', onError: () => errors++),
    ))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('test-vector-style')), findsOneWidget);
    expect(errors, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(disposed, 1);
  });

}
