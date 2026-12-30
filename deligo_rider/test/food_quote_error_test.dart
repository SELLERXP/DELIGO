import 'package:deligo_rider/food_orders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('non-successful HTTP quote reports route or backend error', () {
    expect(foodQuoteFailureCode({'error':'route_unavailable'}, 422), 'route_unavailable');
    expect(foodResult(2, 'route_unavailable'), contains('accessible road'));
    expect(foodQuoteFailureCode({'error':'food_schema_unavailable'}, 503), 'food_schema_unavailable');
    expect(foodQuoteFailureCode(null, 401), 'sign_in_required');
    expect(foodQuoteFailureCode({'error':'sensitive internal data'}, 500), 'unknown');
  });
}
