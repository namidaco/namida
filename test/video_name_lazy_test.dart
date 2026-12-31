import 'package:flutter_test/flutter_test.dart';

import 'package:youtipie/class/publish_time.dart';
import 'package:youtipie/class/streams/video_stream_info.dart';

import 'package:namida/youtube/controller/youtube_info_controller.dart';

VideoStreamInfo _info(String id) => VideoStreamInfo(
  id: id,
  title: 'title of $id',
  durSeconds: 100,
  keywords: [],
  channelName: 'channel',
  channelId: null,
  description: null,
  thumbnails: [],
  viewsCount: null,
  isPrivate: null,
  isUnlisted: null,
  isLiveNow: null,
  isLiveContent: null,
  category: null,
  publishDate: const PublishTime.unknown(),
  uploadDate: const PublishTime.unknown(),
);

void main() {
  final utils = YoutubeInfoController.utils;

  for (final isLookupDone in [true, false]) {
    test('a name that was asked for shows once the video info gets fetched, lookup done: $isLookupDone', () async {
      final id = 'video_$isLookupDone';
      expect(utils.getVideoNameSyncLazy(id), null);
      if (isLookupDone) await pumpEventQueue();
      final refreshBefore = utils.lazyInfoRefresh.value;
      utils.onVideoInfoFetched(id, _info(id));
      await pumpEventQueue();
      expect(utils.lazyInfoRefresh.value, refreshBefore + 1);
      expect(utils.getVideoNameSyncLazy(id), 'title of $id');
      expect(utils.getVideoChannelNameSyncLazy(id), 'channel');
    });
  }

  test('info of a video nobody asked for refreshes nothing', () async {
    final refreshBefore = utils.lazyInfoRefresh.value;
    utils.onVideoInfoFetched('other', _info('other'));
    await pumpEventQueue();
    expect(utils.lazyInfoRefresh.value, refreshBefore);
  });
}
