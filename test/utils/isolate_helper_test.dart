import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/native.dart';
import 'package:plezy/database/app_database.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/services/plex_api_cache.dart';
import 'package:plezy/utils/isolate_helper.dart';

int _countKeys(dynamic decoded, int bump) => (decoded as Map<String, dynamic>).length + bump;

Map<String, dynamic> _doc(int rows) => {
  'MediaContainer': {
    'Metadata': [
      for (var i = 0; i < rows; i++) {'ratingKey': '$i', 'title': 'Título ñ $i ¿?', 'n': i},
    ],
  },
  'extra': 1,
};

void main() {
  group('processJsonOffThread', () {
    test('small body runs inline on the decoded data', () async {
      final doc = _doc(2);
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(doc)));
      expect(bytes.length, lessThan(kInlineJsonProcessLimit));
      expect(await processJsonOffThread(bytes: bytes, data: doc, args: 5, process: _countKeys), 7);
    });

    test('large body is decoded from raw bytes with identical results', () async {
      final doc = _doc(5000);
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(doc)));
      expect(bytes.length, greaterThan(kInlineJsonProcessLimit));
      // `data` is deliberately wrong: the isolate path must use the bytes.
      expect(await processJsonOffThread(bytes: bytes, data: const {}, args: 5, process: _countKeys), 7);
    });

    test('no raw bytes falls back to inline processing', () async {
      expect(await processJsonOffThread(bytes: null, data: _doc(1), args: 0, process: _countKeys), 2);
    });
  });

  test('ApiCache.putRawBytes stores JSON equivalent to put()', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    PlexApiCache.initialize(db);
    final cache = PlexApiCache.instance;
    final doc = _doc(3000);
    final raw = Uint8List.fromList(utf8.encode(jsonEncode(doc)));

    await cache.putRawBytes(ServerId('s'), '/raw', raw);
    await cache.put(ServerId('s'), '/enc', doc);

    expect(await cache.get(ServerId('s'), '/raw'), await cache.get(ServerId('s'), '/enc'));
    expect(await cache.get(ServerId('s'), '/raw'), doc);
  });
}
