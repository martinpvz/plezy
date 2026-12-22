import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/ids.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/models/download_models.dart';
import 'package:plezy/models/download_summary.dart';

import '../test_helpers/media_items.dart';

void main() {
  final sid = ServerId('srv');
  final episodes = [
    for (var i = 1; i <= 4; i++)
      testMediaItem(
        id: 'e$i',
        kind: MediaKind.episode,
        serverId: sid,
        title: 'Ep $i',
        index: i,
        parentIndex: 1,
        parentId: 'season1',
        grandparentId: 'show1',
        grandparentTitle: 'Reino',
      ),
  ];
  final movie = testMediaItem(id: 'm1', kind: MediaKind.movie, serverId: sid, title: 'Marea Alta');

  DownloadProgress p(String key, DownloadStatus status, {int downloaded = 0, int total = 0}) =>
      DownloadProgress(globalKey: key, status: status, downloadedBytes: downloaded, totalBytes: total);

  final metadata = {for (final e in episodes) 'srv:${e.id}': e, 'srv:m1': movie};

  test('groups episodes under their show, in season and episode order, and movies one each', () {
    final groups = groupDownloads(
      downloads: {
        'srv:e3': p('srv:e3', DownloadStatus.queued),
        'srv:e1': p('srv:e1', DownloadStatus.completed),
        'srv:m1': p('srv:m1', DownloadStatus.completed),
        'srv:e2': p('srv:e2', DownloadStatus.completed),
        'srv:gone': p('srv:gone', DownloadStatus.completed), // no metadata yet
        'srv:e4': p('srv:e4', DownloadStatus.cancelled),
      },
      metadata: metadata,
    );
    expect(groups.map((g) => (g.kind, g.key)), [
      (DownloadGroupKind.movie, 'srv:m1'),
      (DownloadGroupKind.series, 'srv:show1'),
    ]);
    final series = groups.last;
    expect(series.title, 'Reino');
    expect(series.leafKeys, ['srv:e1', 'srv:e2', 'srv:e3']);
  });

  test('a series counts episodes done of all not cancelled, and the bytes stored', () {
    final downloads = {
      'srv:e1': p('srv:e1', DownloadStatus.completed, downloaded: 1000, total: 1000),
      'srv:e2': p('srv:e2', DownloadStatus.completed, downloaded: 1000, total: 1000),
      'srv:e3': p('srv:e3', DownloadStatus.downloading, downloaded: 500, total: 1000),
      'srv:e4': p('srv:e4', DownloadStatus.queued),
    };
    final group = groupDownloads(downloads: downloads, metadata: metadata).single;
    final summary = summarizeGroup(group, downloads);
    expect(summary.itemsDone, 2);
    expect(summary.itemsTotal, 4);
    expect(summary.bytesOnDisk, 2500);
    expect(summary.bytesTotal, 4000);
    expect(summary.state, DownloadGroupState.downloading);
    // 2500 of 4000 (the queued episode counts as the average of the others).
    expect(summary.fraction, closeTo(0.625, 0.006));
    expect(summary.timeLeft, isNull, reason: 'no steady speed yet');
  });

  test('time left is bytes left over the summed smoothed speed, rounded up to 5 s', () {
    final downloads = {
      'srv:e1': p('srv:e1', DownloadStatus.completed, downloaded: 1000000, total: 1000000),
      'srv:e2': p('srv:e2', DownloadStatus.downloading, downloaded: 400000, total: 1000000),
      'srv:e3': p('srv:e3', DownloadStatus.queued),
    };
    final group = groupDownloads(downloads: downloads, metadata: metadata).single;
    final summary = summarizeGroup(group, downloads, speedOf: (key) => key == 'srv:e2' ? 100000.0 : null);
    // 600000 left on e2 + one average episode (1000000) = 1.6 MB at 100 kB/s = 16 s, up to 20.
    expect(summary.timeLeft, const Duration(seconds: 20));
  });

  test('state follows the most urgent leaf; failures are counted', () {
    final downloads = {
      'srv:e1': p('srv:e1', DownloadStatus.completed, downloaded: 10, total: 10),
      'srv:e2': p('srv:e2', DownloadStatus.failed),
      'srv:e3': p('srv:e3', DownloadStatus.paused),
    };
    final group = groupDownloads(downloads: downloads, metadata: metadata).single;
    final summary = summarizeGroup(group, downloads);
    expect(summary.state, DownloadGroupState.paused);
    expect(summary.failedCount, 1);
    expect(summary.timeLeft, isNull);
    expect(
      summarizeGroup(group, {...downloads, 'srv:e3': p('srv:e3', DownloadStatus.completed)}).state,
      DownloadGroupState.failed,
    );
  });

  test('summaries with the same numbers are equal, so a row can select on them', () {
    final downloads = {'srv:m1': p('srv:m1', DownloadStatus.downloading, downloaded: 10, total: 100)};
    final group = groupDownloads(downloads: downloads, metadata: metadata).single;
    expect(summarizeGroup(group, downloads), summarizeGroup(group, downloads));
  });

  test('what a failed episode had stored is not progress of the rest', () {
    final downloads = {
      'srv:e1': p('srv:e1', DownloadStatus.failed, downloaded: 900, total: 1000),
      'srv:e2': p('srv:e2', DownloadStatus.downloading, downloaded: 100, total: 1000),
    };
    final group = groupDownloads(downloads: downloads, metadata: metadata).single;
    final summary = summarizeGroup(group, downloads);
    expect(summary.fraction, 0.1);
    // It does take space, though.
    expect(summary.bytesOnDisk, 1000);
  });
}
