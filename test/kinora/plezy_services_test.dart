import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/plezy_services.dart';

void main() {
  test('Plezy-run services are off unless a build opts in', () {
    expect(KinoraPlezyServices.enabled, isFalse);
  });
}
