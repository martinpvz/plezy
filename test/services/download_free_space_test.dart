import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/download_free_space.dart';

void main() {
  test('df output parses to free bytes, anything else to null', () {
    const out = 'Filesystem 1K-blocks Used Available Use% Mounted on\n/dev/sda1 100 40 60 40% /data\n';
    expect(parseDfAvailableBytes(out), 60 * 1024);
    expect(parseDfAvailableBytes(''), isNull);
    expect(parseDfAvailableBytes('garbage'), isNull);
  });
}
