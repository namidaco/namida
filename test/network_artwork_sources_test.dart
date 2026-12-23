// by claude
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/track.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/ui/widgets/network_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  final pickedBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, ...List.filled(32, 1)]);

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('namida_network_artwork_sources_test');
    AppDirs.USER_DATA = '${dir.path}${Platform.pathSeparator}';
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  test('local only: picking an image enables the cache source and shows the saved image', () async {
    settings.imageSourceArtist.replace([LibraryImageSource.local]);
    final info = NetworkArtworkInfo.artist(ArtistIdentifier('local only artist'));
    expect(info.isSavedImageAllowed(), isFalse);

    await info.toManager().setArtworkFile(null, pickedBytes);

    expect(settings.imageSourceArtist.value, [LibraryImageSource.local, LibraryImageSource.cache]);
    expect(info.isSavedImageAllowed(), isTrue);
    expect(info.isNetworkAllowed(), isFalse);
    expect(info.toArtworkIfExistsAndValidAndEnabled()?.readAsBytesSync(), pickedBytes);
  });

  test('removing a picked image leaves the sources as they are', () async {
    settings.imageSourceArtist.replace([LibraryImageSource.local]);
    final info = NetworkArtworkInfo.artist(ArtistIdentifier('removed artist'));

    await info.toManager().setArtworkFile(null, null);

    expect(settings.imageSourceArtist.value, [LibraryImageSource.local]);
  });

  test('last.fm on: picking adds the cache source once', () async {
    settings.imageSourceArtist.replace([LibraryImageSource.lastfm, LibraryImageSource.local]);
    final info = NetworkArtworkInfo.artist(ArtistIdentifier('lastfm artist'));

    await info.toManager().setArtworkFile(null, pickedBytes);
    await info.toManager().setArtworkFile(null, pickedBytes);

    expect(settings.imageSourceArtist.value, [LibraryImageSource.lastfm, LibraryImageSource.local, LibraryImageSource.cache]);
  });

  test('cache only: the saved image shows without allowing network fetches', () {
    settings.imageSourceArtist.replace([LibraryImageSource.cache]);
    final info = NetworkArtworkInfo.artist(ArtistIdentifier('cache only artist'));
    expect(info.isSavedImageAllowed(), isTrue);
    expect(info.isNetworkAllowed(), isFalse);
  });
}
