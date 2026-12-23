// by claude
import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/taglib_res.dart';
import 'package:namida/class/track.dart';
import 'package:namida/core/extensions.dart';

/// finds the artist behind each credited name, using the musicbrainz ids in the library.
class ArtistIdentities {
  final Map<String, ArtistIdentifier> _artistsById;

  /// names are lowercased, an artist is listed under its aliases too.
  final Map<String, List<ArtistIdentifier>> _artistsByName;

  /// names that mean the same artist in every track, so each is looked up once.
  final _artistsByExactName = <String, ArtistIdentifier>{};

  ArtistIdentities._(this._artistsById, this._artistsByName);

  factory ArtistIdentities.of(Iterable<TrackExtended> tracks) {
    final creditsById = <String, _IdCredits>{};
    void addCredit(String name, String id) {
      final credits = creditsById[id] ??= _IdCredits(name);
      credits.add(name);
    }

    for (final track in tracks) {
      final extraTags = track.extraTags;
      if (extraTags == null) continue;
      _readArtists(track, extraTags, addCredit);
      _readAlbumArtists(track, extraTags, addCredit);
    }

    final sameNameCounts = <String, int>{};
    for (final credits in creditsById.values) {
      final mainNameLower = credits.mainNameLower;
      sameNameCounts[mainNameLower] = (sameNameCounts[mainNameLower] ?? 0) + 1;
    }

    final artistsById = <String, ArtistIdentifier>{};
    final artistsByName = <String, List<ArtistIdentifier>>{};
    for (final e in creditsById.entries) {
      final credits = e.value;
      final mainNameLower = credits.mainNameLower;
      final aliases = credits.getAliases();
      final artist = ArtistIdentifier(
        credits.mainName,
        mbId: e.key,
        aliases: aliases,
        isNameShared: sameNameCounts[mainNameLower]! > 1,
      );
      artistsById[e.key] = artist;
      (artistsByName[mainNameLower] ??= []).add(artist);
      for (final alias in aliases) {
        final aliasArtists = artistsByName[alias.toLowerCase()] ??= [];
        final isListed = identical(aliasArtists.lastOrNull, artist);
        if (!isListed) aliasArtists.add(artist);
      }
    }
    return ArtistIdentities._(artistsById, artistsByName);
  }

  bool get hasIds => _artistsById.isNotEmpty;

  /// an artist and album artist with the same name in one track are the same artist, so the id of either one is enough.
  static const _artistsFirst = [_readArtists, _readAlbumArtists];
  static const _albumArtistsFirst = [_readAlbumArtists, _readArtists];

  ArtistIdentifier artistOf(TrackExtended track, String name) => _artistNamed(track, name, _artistsFirst);
  ArtistIdentifier albumArtistOf(TrackExtended track, String name) => _artistNamed(track, name, _albumArtistsFirst);

  List<ArtistIdentifier> artistsOf(TrackExtended track) => _toArtists(track, track.artistsList, _artistsFirst);
  List<ArtistIdentifier> albumArtistsOf(TrackExtended track) => _toArtists(track, track.albumArtistsList, _albumArtistsFirst);

  List<ArtistIdentifier> _toArtists(TrackExtended track, List<String> names, List<_CreditsReader> creditsReaders) {
    if (names.length == 1) return [_artistNamed(track, names[0], creditsReaders)];
    final artists = <ArtistIdentifier>[];
    for (final name in names) {
      final artist = _artistNamed(track, name, creditsReaders);
      if (!artists.contains(artist)) artists.add(artist);
    }
    return artists;
  }

  ArtistIdentifier _artistNamed(TrackExtended track, String name, List<_CreditsReader> creditsReaders) => _artistsByExactName[name] ?? _findArtist(track, name, creditsReaders);

  /// a track without the id joins an artist only by its main name, one badly tagged track can't merge two artists.
  ArtistIdentifier _findArtist(TrackExtended track, String name, List<_CreditsReader> creditsReaders) {
    final nameLower = name.toLowerCase();
    final creditedArtists = _artistsByName[nameLower];
    if (creditedArtists == null) return _artistsByExactName[name] = ArtistIdentifier(name);

    final sameNameArtist = creditedArtists.firstWhereEff((artist) => artist.name.toLowerCase() == nameLower);
    final onlySameNameArtist = sameNameArtist?.isNameShared == true ? null : sameNameArtist;
    if (onlySameNameArtist != null && creditedArtists.length == 1) return _artistsByExactName[name] = onlySameNameArtist;

    ArtistIdentifier? ownArtist;
    final extraTags = track.extraTags;
    if (extraTags != null) {
      for (final readCredits in creditsReaders) {
        readCredits(track, extraTags, (creditedName, id) {
          if (creditedName.toLowerCase() == nameLower) ownArtist ??= _artistsById[id];
        });
      }
    }
    return ownArtist ?? onlySameNameArtist ?? ArtistIdentifier(name);
  }

  /// artists [old] doesn't have, or has with other names.
  Iterable<ArtistIdentifier> changedSince(ArtistIdentities old) {
    return _artistsById.values.where((artist) {
      final oldArtist = old._artistsById[artist.mbId];
      return oldArtist == null || !oldArtist.hasSameNamesAs(artist);
    });
  }

  bool isSameAs(ArtistIdentities other) => _artistsById.length == other._artistsById.length && changedSince(other).isEmpty;

  static bool hasArtistIds(TrackExtended track) {
    final extraTags = track.extraTags;
    if (extraTags == null) return false;
    return extraTags.containsKey(TagLibField.MUSICBRAINZ_ARTISTID) || extraTags.containsKey(TagLibField.MUSICBRAINZ_ALBUMARTISTID);
  }

  static bool didCreditsChange(TrackExtended oldTrack, TrackExtended newTrack) {
    if (!hasArtistIds(oldTrack) && !hasArtistIds(newTrack)) return false;
    if (oldTrack.originalArtist != newTrack.originalArtist || oldTrack.albumArtist != newTrack.albumArtist) return true;
    const creditsFields = [TagLibField.artists, TagLibField.albumArtists, TagLibField.MUSICBRAINZ_ARTISTID, TagLibField.MUSICBRAINZ_ALBUMARTISTID];
    return creditsFields.any((field) => oldTrack.extraTags?[field] != newTrack.extraTags?[field]);
  }

  static void _readArtists(TrackExtended track, Map<String, String> extraTags, _OnCredit onCredit) {
    final idsText = extraTags[TagLibField.MUSICBRAINZ_ARTISTID];
    if (idsText == null || track.hasUnknownArtist) return;
    final namesText = extraTags[TagLibField.artists];
    _pairNamesWithIds(namesText, track.originalArtist, idsText, onCredit);
  }

  static void _readAlbumArtists(TrackExtended track, Map<String, String> extraTags, _OnCredit onCredit) {
    final idsText = extraTags[TagLibField.MUSICBRAINZ_ALBUMARTISTID];
    if (idsText == null || track.hasUnknownAlbumArtist) return;
    final namesText = extraTags[TagLibField.albumArtists];
    _pairNamesWithIds(namesText, track.albumArtist, idsText, onCredit);
  }

  /// only [namesText] is written in the order of the ids, without it a single id belongs to the whole [creditText].
  static void _pairNamesWithIds(String? namesText, String creditText, String idsText, _OnCredit onCredit) {
    const separator = FTagsMultiValues.kSeparator;
    if (!idsText.contains(separator)) {
      final name = namesText ?? creditText;
      if (!name.contains(separator)) onCredit(name.trim(), idsText.trim());
      return;
    }
    if (namesText == null) return;
    final ids = idsText.split(separator);
    final names = namesText.split(separator);
    if (names.length != ids.length) return;
    for (int i = 0; i < ids.length; i++) {
      onCredit(names[i].trim(), ids[i].trim());
    }
  }
}

/// names credited with one id, nearly always a single one.
class _IdCredits {
  final String _firstName;
  int _firstNameCount = 0;

  /// all the names, null while there is only one.
  Map<String, int>? _namesCounts;

  _IdCredits(this._firstName);

  late final String mainName = _findMainName();
  late final String mainNameLower = mainName.toLowerCase();

  void add(String name) {
    final namesCounts = _namesCounts;
    if (namesCounts != null) {
      namesCounts[name] = (namesCounts[name] ?? 0) + 1;
    } else if (name == _firstName) {
      _firstNameCount++;
    } else {
      _namesCounts = {_firstName: _firstNameCount, name: 1};
    }
  }

  /// the most credited one, ties are alphabetical.
  String _findMainName() {
    final namesCounts = _namesCounts;
    if (namesCounts == null) return _firstName;
    String mainName = _firstName;
    int mainNameCount = 0;
    for (final e in namesCounts.entries) {
      final name = e.key;
      final count = e.value;
      if (count < mainNameCount) continue;
      if (count == mainNameCount && name.compareTo(mainName) > 0) continue;
      mainName = name;
      mainNameCount = count;
    }
    return mainName;
  }

  List<String> getAliases() {
    final namesCounts = _namesCounts;
    if (namesCounts == null) return const [];
    return namesCounts.keys.where((name) => name.toLowerCase() != mainNameLower).toFixedList()..sort();
  }
}

typedef _OnCredit = void Function(String name, String id);
typedef _CreditsReader = void Function(TrackExtended track, Map<String, String> extraTags, _OnCredit onCredit);
