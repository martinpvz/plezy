import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/kinora/channels/channel_source.dart';
import 'package:plezy/kinora/data/k_channels_controller.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_server_client.dart';
import 'package:plezy/utils/media_server_http_client.dart' show AbortController;

import '../channels/channel_fakes.dart';

/// A server whose answers wait for [gate] while it is set.
class _GatedServer extends FakeChannelServer {
  Completer<void>? gate;

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    final held = gate;
    if (held != null) await held.future;
    return super.fetchLibraryPagedContent(libraryId, query: query, libraryKind: libraryKind, abort: abort);
  }
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  late _GatedServer server;
  late FakeStudioLister lister;
  late KChannelsRepository repository;
  final libraries = [fakeLibrary('1', MediaKind.movie), fakeLibrary('2', MediaKind.show)];

  MediaServerClient? clientFor(String? id) => id == 'srv' ? server : null;

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
    server = _GatedServer()
      ..add('1', MediaKind.movie, studio: 'Pixar', count: 30)
      ..add('1', MediaKind.movie, studio: 'Netflix', title: 'Half watched', viewOffsetMs: 1200000)
      ..add('1', MediaKind.movie, studio: 'Netflix', count: 3)
      ..add('2', MediaKind.show, network: 'Netflix', title: 'Mid season', viewedLeafCount: 4, count: 2);
    lister = FakeStudioLister(server);
    repository = KChannelsRepository(studioLister: lister.call, store: MemoryChannelsStore());
  });

  group('KChannelsHomeController', () {
    KChannelsHomeController home({Duration startDelay = Duration.zero}) {
      final controller = KChannelsHomeController(repository: repository, startDelay: startDelay);
      addTearDown(controller.dispose);
      return controller;
    }

    void sync(
      KChannelsHomeController controller, {
      List<MediaLibrary>? all,
      Set<String> hidden = const {},
      String? profile = 'adult',
    }) => controller.sync(
      libraries: all ?? libraries,
      hiddenLibraryKeys: hidden,
      profileId: profile,
      clientFor: clientFor,
    );

    test('the first ask waits for the start delay; later ones go out at once', () async {
      final controller = home(startDelay: const Duration(milliseconds: 80));
      sync(controller);
      await _settle();
      expect(lister.calls, 0, reason: 'Home has not settled yet');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(lister.calls, 2);
      expect(controller.channels.value!.map((c) => c.channel.id), ['disneyplus', 'netflix']);
    });

    test('syncing what was already asked asks nothing; a changed set asks once', () async {
      final controller = home();
      sync(controller);
      await _settle();
      sync(controller);
      sync(controller);
      await _settle();
      expect(lister.calls, 2);

      sync(controller, all: [libraries.first]);
      sync(controller, all: [libraries.first]);
      await _settle();
      expect(lister.calls, 3, reason: 'one more library listing, asked once');
    });

    test('hidden libraries are never asked and never in a channel', () async {
      final controller = home();
      sync(controller, hidden: {libraries.last.globalKey});
      await _settle();
      expect(server.queries.map((q) => q.$1).toSet(), {'1'});
      expect(lister.calls, 1);
      expect(controller.channels.value!.map((c) => c.channel.id), ['disneyplus', 'netflix']);
      expect({for (final c in controller.channels.value!) ...c.legs.map((l) => l.libraryId)}, {'1'});

      // The profile un-hides it: asked afresh.
      sync(controller);
      await _settle();
      expect(controller.channels.value!.map((c) => c.channel.id), ['disneyplus', 'netflix']);
    });

    test('a profile switch empties the channels before the next profile is asked', () async {
      final controller = home();
      sync(controller);
      await _settle();
      expect(controller.channels.value, isNotEmpty);

      server.gate = Completer<void>();
      sync(controller, profile: 'kid');
      expect(controller.channels.value, isNull, reason: 'the adult\'s channels are gone at once');
      await _settle();
      expect(controller.channels.value, isNull);
      server.gate!.complete();
      await _settle();
      expect(controller.channels.value, isNotEmpty);
    });

    test('no ask repeats by itself after a failure; retry asks once, however often it is called', () async {
      lister.fail = true;
      final controller = home();
      sync(controller);
      await _settle();
      sync(controller);
      await _settle();
      expect(lister.calls, 2, reason: 'one attempt per library, no loop');
      expect(controller.channels.value, isEmpty);

      lister.fail = false;
      controller
        ..retry()
        ..retry()
        ..retry();
      await _settle();
      expect(lister.calls, 4, reason: 'one more attempt per library');
      expect(controller.channels.value!.map((c) => c.channel.id), ['disneyplus', 'netflix']);
    });

    test('nothing asked after dispose', () async {
      final controller = KChannelsHomeController(repository: repository, startDelay: const Duration(milliseconds: 30));
      sync(controller);
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(lister.calls, 0);
    });
  });

  group('KChannelPageController', () {
    late KChannelSummary netflix;
    late KChannelSummary disney;

    setUp(() async {
      await repository.load(libraries: libraries, clientFor: clientFor);
      netflix = repository.channels.value!.firstWhere((c) => c.channel.id == 'netflix');
      disney = repository.channels.value!.firstWhere((c) => c.channel.id == 'disneyplus');
      server.queries.clear();
    });

    KChannelPageController page(KChannelSummary summary) {
      final controller = KChannelPageController(summary: summary, repository: repository, clientFor: clientFor);
      addTearDown(controller.dispose);
      return controller;
    }

    test('loads each row once, in page order, as hubs the views share', () async {
      final controller = page(netflix);
      var notified = 0;
      controller.addListener(() => notified++);
      controller
        ..ensureAllLoaded()
        ..ensureAllLoaded()
        ..ensureLoaded(KChannelShelfKind.movies);
      await _settle();

      expect(controller.allLoaded, isTrue);
      expect(controller.shown, [
        KChannelShelfKind.recentlyAdded,
        KChannelShelfKind.continueWatching,
        KChannelShelfKind.movies,
        KChannelShelfKind.shows,
      ]);
      expect(notified, 4);
      final hub = controller.hubOf(KChannelShelfKind.movies)!;
      expect(hub.id, 'kinora.channel.netflix.movies');
      expect(hub.title, 'Movies');
      expect(hub.type, 'movie');
      expect(controller.hubOf(KChannelShelfKind.recentlyAdded)!.type, 'mixed');
      expect(hub.size, hub.items.length);
      expect(identical(controller.hubOf(KChannelShelfKind.movies), hub), isTrue);
      // Netflix has a movie selection and a show selection: each of the
      // four rows asks of the ones it needs, once (recent and progress read
      // both, movies the first, shows the second).
      final asked = [for (final q in server.queries) '${q.$2.kind!.name}/${q.$2.sort!.field}/${q.$2.limit}'];
      expect(
        asked,
        unorderedEquals([
          'movie/addedAt/24',
          'show/addedAt/24',
          'movie/lastViewedAt/96',
          'show/lastViewedAt/96',
          'movie/originallyAvailableAt/24',
          'show/originallyAvailableAt/24',
        ]),
      );
    });

    test('a row without titles is left out', () async {
      final controller = page(disney)..ensureAllLoaded();
      await _settle();
      expect(controller.isLoaded(KChannelShelfKind.shows), isTrue);
      expect(controller.shown, [KChannelShelfKind.recentlyAdded, KChannelShelfKind.movies]);
      expect(controller.hubOf(KChannelShelfKind.continueWatching), isNull);
      expect(controller.failed(KChannelShelfKind.shows), isFalse);
    });

    test('failure: nothing asks again by itself; retry asks once per failed row, past the cache', () async {
      server.failures = 1000;
      final controller = page(netflix)..ensureAllLoaded();
      await _settle();
      controller.ensureAllLoaded();
      await _settle();
      expect(controller.allLoaded, isTrue);
      expect(controller.shown, isEmpty);
      expect(KChannelPageController.order.where(controller.failed), isNotEmpty);
      final asked = server.queries.length;
      await _settle();
      expect(server.queries, hasLength(asked), reason: 'no loop');

      server.failures = 0;
      server.queries.clear();
      controller
        ..retry()
        ..retry();
      await _settle();
      expect(controller.shown, isNotEmpty);
      expect(KChannelPageController.order.where(controller.failed), isEmpty);
      final second = server.queries.length;
      expect(second, greaterThan(0));
      // Nothing left to retry: asking again asks nothing.
      controller.retry();
      await _settle();
      expect(server.queries, hasLength(second));
    });

    test('a profile switch forgets the shelves and drops answers on their way', () async {
      final controller = page(netflix);
      server.gate = Completer<void>();
      controller.ensureAllLoaded();
      await _settle();
      repository.adoptProfile('adult');
      repository.adoptProfile('kid');
      expect(controller.isStale, isTrue);
      server.gate!.complete();
      await _settle();
      expect(controller.shown, isEmpty);
      expect(controller.isLoaded(KChannelShelfKind.movies), isFalse);
      controller
        ..ensureAllLoaded()
        ..retry();
      server.queries.clear();
      await _settle();
      expect(server.queries, isEmpty, reason: 'a page of the previous profile asks nothing more');
    });

    test('a profile switch clears shelves already shown', () async {
      final controller = page(netflix)..ensureAllLoaded();
      await _settle();
      expect(controller.shown, isNotEmpty);
      repository.adoptProfile('adult');
      expect(controller.shown, isEmpty);
      expect(controller.shelfOf(KChannelShelfKind.movies), isNull);
    });

    test('see all pages contiguously, through one pager', () async {
      final controller = page(disney);
      final all = <MediaItem>[];
      while (true) {
        final next = await controller.loadPage(KChannelShelfKind.movies, all.length, 20);
        if (next.items.isEmpty) break;
        expect(next.offset, all.length);
        all.addAll(next.items);
      }
      expect(all, hasLength(30));
      expect(all.map((i) => i.globalKey).toSet(), hasLength(30));
      // Going back over a page asks the server nothing.
      final asked = server.queries.length;
      final again = await controller.loadPage(KChannelShelfKind.movies, 0, 20);
      expect(again.items.map((i) => i.id), all.take(20).map((i) => i.id));
      expect(server.queries, hasLength(asked));
      // Offsets requested of the server never skip or overlap.
      final offsets = [for (final q in server.queries) q.$2.offset];
      expect(offsets, [0]);
    });
  });
}
