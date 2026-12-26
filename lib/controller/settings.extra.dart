part of 'settings_controller.dart';

/// state that changes all the time (tab and page indexes, window bounds, expansion states, effect toggles).
/// preferences a user sets once go in [_SettingsController] or a feature file instead.
class _ExtraSettings extends _SettingsKeysWriter {
  _ExtraSettings._internal();

  static const _kDefaultLibraryTab = isKuru ? LibraryTab.playlists : LibraryTab.tracks;

  bool _isSignedInYT() => YoutubeAccountController.current.activeAccountChannel.value != null;

  int getPreferredTabIndexIfLoggedInYT() => _isSignedInYT() ? 1 : 0;

  late final selectedLibraryTab = _keyEnum('selectedLibraryTab', _kDefaultLibraryTab, LibraryTab.values);
  late final staticLibraryTab = _keyEnum('staticLibraryTab', _kDefaultLibraryTab, LibraryTab.values);
  late final autoLibraryTab = _key('autoLibraryTab', true);
  late final libraryTabGroupVariants = _keyMap<LibraryTab, LibraryTab>(
    'libraryTabGroupVariants',
    const {},
    key: LibraryTab.values.asCodec(),
    value: LibraryTab.values.asCodec(),
  );
  late final ytInitialHomePage = _keyEnum('ytInitialHomePage', YTHomePages.playlists, YTHomePages.values);
  late final ytHomeSectionSources = _keyMap<YTHomePages, YTHomeSource>(
    'ytHomeSectionSources',
    const {},
    key: YTHomePages.values.asCodec(),
    value: YTHomeSource.values.asCodec(),
  );

  late final recentSearchesEnabled = _key('recentSearchesEnabled', false);
  late final recentSearches = _keyList<String>('recentSearches', const []);

  static const _maxRecentSearches = 20;

  late final recentColors = _keyList<int>('recentColors', const []);

  static const _maxRecentColors = 12;

  late final floatingArtworkEffect = _key('floatingArtworkEffect', false);
  late final tiltingCardsEffect = _key('tiltingCardsEffect', false);
  late final reduceAnimations = _key('reduceAnimations', false);
  late final jellysInvasion = _key<bool?>('jellysInvasion', null);
  late final jellysPalette = _key('jellysPalette', false);
  late final effectsSeasonAnnounced = _key<String?>('effectsSeasonAnnounced', null);
  late final namiweenOfferedYear = _key<int?>('namiweenOfferedYear', null);
  late final artistAlbumsExpanded = _key('artistAlbumsExpanded', true);
  late final artistSinglesExpanded = _key('artistSinglesExpanded', false); // cuz no space
  late final artistsMapGraphLayout = _key('artistsMapGraphLayout', true);
  late final memoryMapView = _keyEnum('memoryMapView', MemoryMapView.months, MemoryMapView.values);
  late final homePinnedType = _key<PinnedItemType?>('homePinnedType', null, codec: PinnedItemType.values.asCodec());

  late final lastPlayedIndex = _key('lastPlayedIndex', 0);

  late final ytAddToPlaylistsTabIndex = _key<int?>('ytAddToPlaylistsTabIndex', null);
  late final audioConfigPageIndex = _key('audioConfigPageIndex', 0);
  late final widePlayerPageIndex = _key<int?>('widePlayerPageIndex', null);

  late final windowMaximized = _key('windowMaximized', false);
  late final windowBounds = _key<Rect?>('windowBounds', null, codec: const _RectCodec());
  late final miniLyricsWindowBounds = _key<Rect?>('miniLyricsWindowBounds', null, codec: const _RectCodec());

  void setSelectedLibraryTab(LibraryTab tab) {
    transaction(() {
      selectedLibraryTab.save(tab);
      if (tab.groupVariants.isNotEmpty) libraryTabGroupVariants.update((variants) => variants[tab.group] = tab);
    });
  }

  YTHomeSource getYTHomeSectionSource(YTHomePages section) {
    final savedSource = ytHomeSectionSources.value[section];
    if (savedSource != null) return savedSource;
    final sources = section.sources;
    final preferredSource = _isSignedInYT() ? YTHomeSource.youtube : YTHomeSource.local;
    if (sources.contains(preferredSource)) return preferredSource;
    return sources.first;
  }

  void setYTHomeSectionSource(YTHomePages section, YTHomeSource source) {
    ytHomeSectionSources.update((sources) => sources[section] = source);
  }

  void setRecentSearchesEnabled(bool enabled) {
    transaction(() {
      recentSearchesEnabled.save(enabled);
      if (!enabled) recentSearches.reset();
    });
  }

  void addRecentSearch(String text) {
    if (!recentSearchesEnabled.value) return;
    if (recentSearches.value.firstOrNull == text) return;
    recentSearches.update(
      (list) {
        list.remove(text);
        list.insert(0, text);
        if (list.length > _maxRecentSearches) list.length = _maxRecentSearches;
      },
    );
  }

  void removeRecentSearch(String text) {
    recentSearches.update((list) => list.remove(text));
  }

  void clearRecentSearches() {
    recentSearches.reset();
  }

  void addRecentColor(int color) {
    if (recentColors.value.firstOrNull == color) return;
    recentColors.update(
      (list) {
        list.remove(color);
        list.insert(0, color);
        if (list.length > _maxRecentColors) list.length = _maxRecentColors;
      },
    );
  }

  @override
  void _migrateKeys() {
    final sectionSources = <String, String>{};
    void migrateSectionIndex(String oldName, YTHomePages section) {
      final index = _dropKey(oldName);
      final source = switch (index) {
        0 => YTHomeSource.local,
        1 => YTHomeSource.youtube,
        _ => null,
      };
      if (source != null) sectionSources[section.name] = source.name;
    }

    migrateSectionIndex('ytHomePageIndex', YTHomePages.home);
    migrateSectionIndex('ytChannelsPageIndex', YTHomePages.channels);
    migrateSectionIndex('ytPlaylistsPageIndex', YTHomePages.playlists);
    if (sectionSources.isNotEmpty) _raw['ytHomeSectionSources'] = sectionSources;
    _dropKey('artistEpsExpanded');
  }

  @override
  void _onLoaded() {
    if (!autoLibraryTab.value) selectedLibraryTab._setValue(staticLibraryTab.value);
  }

  @override
  String get filePath => AppPaths.SETTINGS_EXTRA;
}

class _RectCodec extends _SettingsCodec<Rect?> {
  const _RectCodec();

  @override
  Rect? decode(dynamic json) {
    if (json is! Map) return null;
    final l = json['l'];
    final t = json['t'];
    final r = json['r'];
    final b = json['b'];
    if (l is! num || t is! num || r is! num || b is! num) return null;
    return Rect.fromLTRB(
      l.toDouble(),
      t.toDouble(),
      r.toDouble(),
      b.toDouble(),
    );
  }

  @override
  Object? encode(Rect? value) {
    if (value == null) return null;
    return {
      'l': value.left,
      't': value.top,
      'r': value.right,
      'b': value.bottom,
    };
  }
}
