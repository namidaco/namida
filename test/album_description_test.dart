// by claude
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/track.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';

void main() {
  late Directory dir;
  int pathCounter = 0;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_album_description_test');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  Track trackOf({String description = '', String synopsis = '', String comment = ''}) {
    final trExt = kDummyExtendedTrack.copyWith(
      path: '/music/${pathCounter++}.mp3',
      description: description,
      synopsis: synopsis,
      comment: comment,
      generatePathHash: false,
    );
    Indexer.inst.allTracksMappedByPath[trExt.path] = trExt;
    return trExt.asTrack();
  }

  test('only a description that all tracks share is the album one', () {
    final a = trackOf(description: 'about the album');
    final b = trackOf(description: 'about the album');
    final other = trackOf(description: 'about the track');
    final empty = trackOf();

    expect([a, b].computeAlbumDescription(), 'about the album');
    expect([a, b, other].computeAlbumDescription(), null);
    expect([a, b, empty].computeAlbumDescription(), null);
    expect([empty, a, b].computeAlbumDescription(), null);
    expect([empty, trackOf()].computeAlbumDescription(), null);
  });

  test('the only track of an album has a description of its own', () {
    expect([trackOf(description: 'about the track')].computeAlbumDescription(), null);
    expect(<Track>[].computeAlbumDescription(), null);
  });

  test('synopsis when there is no shared description, never the comment', () {
    final a = trackOf(description: 'first', synopsis: 'the synopsis', comment: 'link');
    final b = trackOf(description: 'second', synopsis: 'the synopsis', comment: 'link');
    expect([a, b].computeAlbumDescription(), 'the synopsis');
    expect([trackOf(comment: 'link'), trackOf(comment: 'link')].computeAlbumDescription(), null);
  });
}
