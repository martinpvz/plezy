import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/kinora/detail/detail_trailer.dart';
import 'package:plezy/kinora/home/trailer_source_cache.dart';

void main() {
  late DateTime clock;
  late bool allowed;
  late int lookups;
  late KTrailerSourceCache cache;

  final source = KTrailerSource(uri: Uri.parse('https://server.test/t.mp4'));

  setUp(() {
    clock = DateTime(2026, 1, 1);
    allowed = true;
    lookups = 0;
    cache = KTrailerSourceCache(allowed: () async => allowed, now: () => clock);
  });

  Future<KTrailerLookup> found() async {
    lookups++;
    return (source: source, definitive: true);
  }

  test('a source is kept for four minutes, then looked up again', () async {
    expect(await cache.get('a', found), same(source));
    expect(await cache.get('a', found), same(source));
    expect(lookups, 1);
    clock = clock.add(const Duration(minutes: 4, seconds: 1));
    expect(await cache.get('a', found), same(source));
    expect(lookups, 2);
  });

  test('a genuine "no trailer" is remembered', () async {
    Future<KTrailerLookup> none() async {
      lookups++;
      return (source: null, definitive: true);
    }

    expect(await cache.get('a', none), isNull);
    clock = clock.add(const Duration(minutes: 1));
    expect(await cache.get('a', none), isNull);
    expect(lookups, 1);
  });

  test('a failed lookup (thrown, or not definitive) is retried once its short life is over', () async {
    var offline = true;
    Future<KTrailerLookup> flaky() async {
      lookups++;
      if (offline) throw StateError('network down');
      return (source: source, definitive: true);
    }

    expect(await cache.get('a', flaky), isNull);
    // Within the short life the failure is shared, not hammered.
    expect(await cache.get('a', flaky), isNull);
    expect(lookups, 1);

    offline = false;
    clock = clock.add(const Duration(seconds: 16));
    expect(
      await cache.get('a', flaky),
      same(source),
      reason: 'the network is back: the title is not "without trailer"',
    );
    expect(lookups, 2);

    final other = KTrailerSourceCache(allowed: () async => true, now: () => clock);
    var calls = 0;
    Future<KTrailerLookup> noClient() async {
      calls++;
      return (source: null, definitive: false);
    }

    await other.get('b', noClient);
    clock = clock.add(const Duration(seconds: 16));
    await other.get('b', noClient);
    expect(calls, 2);
  });

  test('Wi-Fi only is checked at every use: a cached URL is not played after switching to mobile data', () async {
    expect(await cache.get('a', found), same(source));
    allowed = false;
    expect(await cache.get('a', found), isNull, reason: 'cached, but the link no longer allows it');
    expect(lookups, 1);
    allowed = true;
    expect(await cache.get('a', found), same(source), reason: 'back on Wi-Fi the same URL is good again');
    expect(lookups, 1);
  });

  test('nothing is fetched while a trailer is not allowed', () async {
    allowed = false;
    expect(await cache.get('a', found), isNull);
    expect(lookups, 0);
  });

  test('clear forgets every entry', () async {
    await cache.get('a', found);
    cache.clear();
    await cache.get('a', found);
    expect(lookups, 2);
  });
}
