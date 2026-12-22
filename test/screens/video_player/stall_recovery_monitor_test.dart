import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/screens/video_player/stall_recovery_monitor.dart';

void main() {
  ({StallRecoveryMonitor monitor, List<String> events, void Function(HealthStatus) set, int Function() probes})
  build() {
    var health = HealthStatus.online;
    var probes = 0;
    final events = <String>[];
    final monitor = StallRecoveryMonitor(
      checkHealth: () async {
        probes++;
        return health;
      },
      onServerBack: () async => events.add('back'),
    );
    return (monitor: monitor, events: events, set: (h) => health = h, probes: () => probes);
  }

  test('nothing is probed before the stall has lasted five seconds', () {
    fakeAsync((async) {
      final h = build();
      h.monitor.onBuffering(true);
      async.elapse(const Duration(seconds: 4, milliseconds: 900));
      expect(h.probes(), 0);
      async.elapse(const Duration(milliseconds: 200));
      expect(h.probes(), 1);
      h.monitor.dispose();
    });
  });

  test('a short stall that ends never probes', () {
    fakeAsync((async) {
      final h = build();
      h.monitor.onBuffering(true);
      async.elapse(const Duration(seconds: 3));
      h.monitor.onBuffering(false);
      async.elapse(const Duration(minutes: 5));
      expect(h.probes(), 0);
    });
  });

  test('a slow buffer on a server that always answers never reloads', () {
    fakeAsync((async) {
      final h = build();
      h.monitor.onBuffering(true);
      async.elapse(const Duration(minutes: 10));
      expect(h.probes(), greaterThan(3));
      expect(h.events, isEmpty);
      expect(h.monitor.serverUnreachable, isFalse);
      h.monitor.dispose();
    });
  });

  test('a server that answers again after being unreachable reloads once, within the next probe', () {
    fakeAsync((async) {
      final h = build();
      h.set(HealthStatus.offline);
      h.monitor.onBuffering(true);
      async.elapse(const Duration(seconds: 6));
      expect(h.monitor.serverUnreachable, isTrue);
      expect(h.events, isEmpty);

      h.set(HealthStatus.online);
      async.elapse(const Duration(seconds: 2));
      expect(h.events, ['back']);
      expect(h.monitor.serverUnreachable, isFalse);

      async.elapse(const Duration(minutes: 5));
      expect(h.events, ['back'], reason: 'it answered all along since; nothing more to reload');
      h.monitor.dispose();
    });
  });

  test('probes back off to a cap while the server stays down', () {
    fakeAsync((async) {
      final h = build();
      h.set(HealthStatus.offline);
      h.monitor.onBuffering(true);
      // 5, +2, +4, +8, +15, then every 30 s.
      async.elapse(const Duration(seconds: 34));
      expect(h.probes(), 5);
      async.elapse(const Duration(seconds: 90));
      expect(h.probes(), 8);
      h.monitor.dispose();
    });
  });

  test('a refusal is an answer: neither unreachable nor a reason to reload', () {
    fakeAsync((async) {
      final h = build();
      h.set(HealthStatus.authError);
      h.monitor.onBuffering(true);
      async.elapse(const Duration(minutes: 1));
      expect(h.monitor.serverUnreachable, isFalse);
      expect(h.events, isEmpty);
      h.monitor.dispose();
    });
  });

  test('playback resuming ends the stall and forgets the outage', () {
    fakeAsync((async) {
      final h = build();
      h.set(HealthStatus.offline);
      h.monitor.onBuffering(true);
      async.elapse(const Duration(seconds: 6));
      expect(h.monitor.serverUnreachable, isTrue);
      h.monitor.onBuffering(false);
      expect(h.monitor.serverUnreachable, isFalse);
      final before = h.probes();
      async.elapse(const Duration(minutes: 5));
      expect(h.probes(), before);
    });
  });

  test('the owner hears the verdict, and keeps it when the monitor is disposed', () {
    fakeAsync((async) {
      final changes = <bool>[];
      var health = HealthStatus.offline;
      final monitor = StallRecoveryMonitor(
        checkHealth: () async => health,
        onServerBack: () async {},
        onUnreachableChanged: changes.add,
      );
      monitor.onBuffering(true);
      async.elapse(const Duration(seconds: 6));
      expect(changes, [true]);
      monitor.dispose();
      expect(changes, [true], reason: 'teardown must not clear what the exit still needs');
      health = HealthStatus.online;
    });
  });
}
