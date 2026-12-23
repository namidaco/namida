// by claude
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:namida/class/color_m.dart';
import 'package:namida/class/file_parts.dart';
import 'package:namida/class/lang.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/ui/widgets/network_artwork.dart';

void main() {
  late Directory root;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    root = Directory.systemTemp.createTempSync('namida_color_palette_keys');
    AppDirs.USER_DATA = '${root.path}${Platform.pathSeparator}';
    Directory(AppDirs.PALETTES).createSync(recursive: true);
    Directory(AppDirs.ARTWORKS_ARTISTS).createSync(recursive: true);
    Language.inst.update(language: NamidaLanguage.fromCode('en'));
    await Player.inst.initializePlayer();
  });
  tearDownAll(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  const red = Color(0xFFE53935);
  const blue = Color(0xFF1E88E5);
  const white = Color(0xFFFFFFFF);
  final originalPalette = NamidaColor.create(used: red, palette: const [red, blue, Color(0xFF8E2424)]);

  Future<void> seedTrackPalette(Track track, NamidaColor nc) async {
    final key = track.cacheKeyForImage(AppDirs.PALETTES);
    await FileParts.join(AppDirs.PALETTES, '$key.palette').writeAsJsonAtomic(nc.toJson());
  }

  Future<NamidaColor> readRaw(Track track, NetworkArtworkInfo? info) {
    return CurrentColor.inst.getTrackColors(track, networkArtworkInfo: info, delightnedAndAlpha: false);
  }

  test('artist without a saved artwork reads back the edited color', () async {
    final track = Track.explicit('/music/no_saved_artwork.m4a');
    final info = NetworkArtworkInfo.artist(ArtistIdentifier('artist without saved artwork'));
    await seedTrackPalette(track, originalPalette);
    expect((await readRaw(track, info)).used, red);

    final newNC = NamidaColor.create(used: white, palette: originalPalette.palette);
    await CurrentColor.inst.setTrackColorPalettes([track], networkArtworkInfo: info, newNC: newNC);

    expect((await readRaw(track, info)).used, white);
    expect((await readRaw(track, null)).used, white);
  });

  test('artist with a saved artwork edits only that artwork palette', () async {
    final track = Track.explicit('/music/with_saved_artwork.m4a');
    final info = NetworkArtworkInfo.artist(ArtistIdentifier('artist with saved artwork'));
    await seedTrackPalette(track, originalPalette);
    info.toArtworkLocation().writeAsBytesSync([1, 2, 3]);

    final newNC = NamidaColor.create(used: white, palette: const [white, blue]);
    await CurrentColor.inst.setTrackColorPalettes([track], networkArtworkInfo: info, newNC: newNC);

    expect((await readRaw(track, info)).used, white);
    expect(FileParts.join(AppDirs.PALETTES, '${info.toPaletteKey()}.palette').existsSync(), true);
    expect((await readRaw(track, null)).used, red);
  });

  test('raw colors stay raw after a delightned read', () async {
    final track = Track.explicit('/music/delightned_first.m4a');
    await seedTrackPalette(track, originalPalette);

    final delightned = await CurrentColor.inst.getTrackColors(track, networkArtworkInfo: null);
    expect(delightned.used, isNot(red));

    expect((await readRaw(track, null)).used, red);
    expect(CurrentColor.inst.getTrackColorsSync(track, networkArtworkInfo: null, delightnedAndAlpha: false)?.used, red);
  });

  test('restore defaults without extractable colors drops the edited color', () async {
    final track = Track.explicit('/music/restore_defaults.m4a');
    final info = NetworkArtworkInfo.artist(ArtistIdentifier('artist restore defaults'));
    info.toArtworkLocation().writeAsBytesSync([1, 2, 3]);

    final newNC = NamidaColor.create(used: white, palette: const [white, blue]);
    await CurrentColor.inst.setTrackColorPalettes([track], networkArtworkInfo: info, newNC: newNC);
    expect((await readRaw(track, info)).used, white);

    await CurrentColor.inst.setTrackColorPalettes([track], networkArtworkInfo: info, newNC: null);
    expect((await readRaw(track, info)).used, isNull);
  });
}
