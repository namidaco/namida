import 'dart:async';

import 'package:flutter/material.dart';

import 'package:namico_subscription_manager/core/enum.dart';
import 'package:youtipie/class/cache_details.dart';
import 'package:youtipie/class/execute_details.dart';
import 'package:youtipie/class/items_sort.dart';
import 'package:youtipie/class/map_serializable.dart';
import 'package:youtipie/class/result_wrapper/list_wrapper_base.dart';
import 'package:youtipie/core/enum.dart';

import 'package:namida/base/pull_to_refresh.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/search_box_manager.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/scroll_search_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/expandable_box.dart';
import 'package:namida/ui/widgets/settings/extra_settings.dart';
import 'package:namida/youtube/controller/youtube_account_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/pages/user/youtube_account_manage_page.dart';

typedef YoutubeMainPageFetcherItemBuilder<T, W> = Widget? Function(T item, int index, W list);

abstract class YoutubeMainPageFetcherActions<W> {
  W? get currentList;
  Future<void> forceFetchFeed();
  void updateList(W? list);

  /// for items mutated in place, ex. a notification removed by its own menu.
  void refreshList();
}

final _resultsFetchTime = <ValueKey, DateTime>{};

class YoutubeMainPageFetcherAccBase<W extends YoutiPieListWrapper<T>, T extends MapSerializable> extends StatefulWidget {
  final bool transparentShimmer;
  final YoutiPieOperation operation;
  final String title;
  final Widget Function(Rxn<W> resultRx, Widget refreshIconWidget)? headerBuilder;
  final EdgeInsetsGeometry? headerPadding;
  final CacheDetails<W> cacheReader;
  final Future<W?> Function(CacheDetails<W> reader)? cacheReadFn;
  final Future<W?> Function(ExecuteDetails details) networkFetcher;
  final bool isSortable;
  final Widget dummyCard;
  final double? itemExtent;
  final YoutubeMainPageFetcherItemBuilder<T, W> itemBuilder;
  final Widget? Function(W list, YoutubeMainPageFetcherItemBuilder<T, W> itemBuilder, Widget dummyCard)? sliverListBuilder;
  final bool showRefreshInsteadOfRefreshing;
  final ValueKey? fetchTimeMapKey;
  final LibraryTab? libraryTab;

  /// Provides search capability, a search box is shown when this is provided.
  /// [sliverListBuilder] must be null.
  final String? Function(T item)? searchTextResolver;
  final String? searchHintText;

  final Widget? pageHeader;
  final Widget? headerTrailing;
  final void Function()? onHeaderTap;
  final bool isHorizontal;
  final double? horizontalHeight;
  final double topPadding;
  final double? bottomPadding;
  final Future<void> Function()? onPullToRefresh;
  final bool enablePullToRefresh;
  final void Function(W? result)? onListUpdated;
  final void Function(Rxn<W> wrapper)? onInitState;
  final void Function(Rxn<W> wrapper)? onDispose;

  const YoutubeMainPageFetcherAccBase({
    super.key,
    required this.transparentShimmer,
    required this.operation,
    required this.title,
    this.headerBuilder,
    this.headerPadding,
    required this.cacheReader,
    this.cacheReadFn,
    required this.networkFetcher,
    this.isSortable = false,
    required this.dummyCard,
    required this.itemExtent,
    required this.itemBuilder,
    this.sliverListBuilder,
    this.showRefreshInsteadOfRefreshing = false,
    this.fetchTimeMapKey,
    this.libraryTab,
    this.searchTextResolver,
    this.searchHintText,
    this.pageHeader,
    this.headerTrailing,
    this.onHeaderTap,
    this.isHorizontal = false,
    this.horizontalHeight,
    this.topPadding = 24.0,
    this.bottomPadding,
    this.onPullToRefresh,
    this.enablePullToRefresh = true,
    this.onListUpdated,
    this.onInitState,
    this.onDispose,
  });

  @override
  State<YoutubeMainPageFetcherAccBase> createState() => _YoutubePageState<W, T>();
}

class _YoutubePageState<W extends YoutiPieListWrapper<T>, T extends MapSerializable> extends State<YoutubeMainPageFetcherAccBase<W, T>>
    with TickerProviderStateMixin, PullToRefreshMixin
    implements YoutubeMainPageFetcherActions<W> {
  ValueKey get _getFetchTimeMapKey => widget.fetchTimeMapKey ?? ValueKey(W);

  @override
  bool get enablePullToRefresh => widget.enablePullToRefresh;

  @override
  double get maxDistance => 64.0;

  @override
  W? get currentList => _currentFeed.value;

  @override
  Future<void> forceFetchFeed() => _fetchFeedSilent();

  @override
  void updateList(W? list) {
    _currentFeed.value = list;
    _lastFetchWasCached.value = false;
  }

  @override
  void refreshList() => _currentFeed.refresh();

  void _onListUpdated() {
    widget.onListUpdated!(_currentFeed.value);
  }

  final _controller = NamidaScrollController.create();
  final _isLoadingCurrentFeed = false.obs;
  final _isLoadingNext = false.obs;
  final _lastFetchWasCached = false.obs;
  final _refreshButtonShown = false.obs;
  final _currentFeed = Rxn<W>();
  Rxn<YoutiPieItemsSort>? _currentSort;

  SearchBoxManager? _searchBoxManager;

  bool get _hasConnection => ConnectivityController.inst.hasConnection;
  void _showNetworkError() {
    Timer(Duration.zero, () {
      snackyy(
        title: "${lang.error} (${lang.videos})",
        message: lang.noNetworkAvailableToFetchData,
        isError: true,
        top: false,
      );
    });
  }

  void _onInit({bool forceRequest = false}) async {
    bool needNewRequest = false;
    bool preferPromptRefreshing = false;

    if (forceRequest) {
      needNewRequest = true;
    } else {
      final lastFetchedTime = _resultsFetchTime[_getFetchTimeMapKey];
      if (_hasConnection) {
        if (lastFetchedTime == null) {
          needNewRequest = true;
          _refreshButtonShown.value = true;
        } else if (lastFetchedTime.difference(DateTime.now()).abs() > const Duration(seconds: 180)) {
          needNewRequest = true;
          _refreshButtonShown.value = true;
          if (widget.showRefreshInsteadOfRefreshing) preferPromptRefreshing = true;
        }
      }
    }

    final cachedFeed = await widget.cacheReadFn?.call(widget.cacheReader) ?? await widget.cacheReader.read().ignoreError();
    if (cachedFeed != null) {
      _currentFeed.value = cachedFeed;
      _lastFetchWasCached.value = true;
      if (needNewRequest) {
        if (preferPromptRefreshing) {
          _refreshButtonShown.value = true;
        } else {
          if (widget.enablePullToRefresh) {
            onRefresh(_fetchFeedSilent, forceProceed: true);
          } else {
            _fetchFeedSilent();
          }
        }
      }
    } else {
      _fetchFeed();
    }
  }

  void _onAccChanged() {
    final isSignedIn = YoutubeAccountController.current.activeAccountChannel.value != null;
    if (isSignedIn || !widget.operation.requiresAccount) {
      _onInit(forceRequest: true);
    } else {
      _currentFeed.value = null;
      _lastFetchWasCached.value = false;
      _refreshButtonShown.value = false;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.isSortable) _currentSort = Rxn<YoutiPieItemsSort>();
    if (widget.searchTextResolver != null) {
      _searchBoxManager = SearchBoxManager();
    }
    widget.onInitState?.call(_currentFeed);
    YoutubeAccountController.current.addOnAccountChanged(_onAccChanged);
    if (widget.onListUpdated != null) _currentFeed.addListener(_onListUpdated);
    final libraryTab = widget.libraryTab;
    if (libraryTab != null) ScrollSearchController.inst.registerPageScrollController(libraryTab, _controller);
    Timer(Duration.zero, _onInit); // delayed to prevent setState error when snackbar is shown
  }

  @override
  void dispose() {
    widget.onDispose?.call(_currentFeed);
    if (widget.onListUpdated != null) _currentFeed.removeListener(_onListUpdated);
    YoutubeAccountController.current.removeOnAccountChanged(_onAccChanged);
    final libraryTab = widget.libraryTab;
    if (libraryTab != null) ScrollSearchController.inst.unregisterPageScrollController(libraryTab, _controller);

    _controller.dispose();
    _isLoadingCurrentFeed.close();
    _currentFeed.close();
    _currentSort?.close();
    _lastFetchWasCached.close();
    _searchBoxManager?.dispose();
    super.dispose();
  }

  Future<void> _fetchFeed() async {
    if (!_hasConnection) return _showNetworkError();

    _lastFetchWasCached.value = false;
    _refreshButtonShown.value = false;
    _isLoadingCurrentFeed.value = true;
    if (!YoutubeInfoController.didInit) await YoutubeInfoController.waitForInit;
    final val = await widget.networkFetcher(ExecuteDetails.kForceRequest);
    _resultsFetchTime[_getFetchTimeMapKey] = DateTime.now();
    _isLoadingCurrentFeed.value = false;
    if (val != null) {
      _currentFeed.value = val;
    } else {
      _lastFetchWasCached.value = true;
      _refreshButtonShown.value = true;
    }
  }

  Future<void> _fetchFeedSilent() async {
    if (!_hasConnection) return _showNetworkError();

    if (!YoutubeInfoController.didInit) await YoutubeInfoController.waitForInit;
    final val = await widget.networkFetcher(ExecuteDetails.kForceRequest);
    _resultsFetchTime[_getFetchTimeMapKey] = DateTime.now();
    if (val != null) {
      _currentFeed.value = val;
      _lastFetchWasCached.value = false;
      _refreshButtonShown.value = false;
    } else {
      _lastFetchWasCached.value = true;
    }
  }

  Widget _buildDefaultSliverList(W listItems) {
    final searchBoxManager = _searchBoxManager;
    if (searchBoxManager == null) return _buildDefaultSliverListRaw(listItems, listItems.items);
    final searchTextResolver = widget.searchTextResolver;
    if (searchTextResolver == null) return _buildDefaultSliverListRaw(listItems, listItems.items);
    final searchQuery = searchBoxManager.searchQuery;
    return ObxO(
      rx: searchQuery,
      builder: (context, query) {
        List<T>? filteredItems;
        if (query.isNotEmpty) {
          filteredItems = searchBoxManager.filterPlaylistNamesWithResolver(listItems.items, query, searchTextResolver);
        }
        return _buildDefaultSliverListRaw(listItems, filteredItems ?? listItems.items);
      },
    );
  }

  Widget _buildDefaultSliverListRaw(W listItems, List<T> items) {
    return widget.itemExtent == null
        ? SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final item = items[i];
              return widget.itemBuilder(item, i, listItems);
            },
          )
        : SliverFixedExtentList.builder(
            itemCount: items.length,
            itemExtent: widget.itemExtent!,
            itemBuilder: (context, i) {
              final item = items[i];
              return widget.itemBuilder(item, i, listItems);
            },
          );
  }

  Future<bool> _fetchFeedNext() async {
    bool fetched = false;
    final feed = _currentFeed;
    if (feed.value?.canFetchNext != true) return fetched;

    _isLoadingNext.value = true;
    fetched = await feed.value?.fetchNext() ?? false;
    if (fetched == true) feed.refresh();
    _isLoadingNext.value = false;
    return fetched;
  }

  @override
  Widget build(BuildContext context) {
    final searchBoxManager = _searchBoxManager;
    Widget headerTitle = NamidaText(
      widget.title,
      style: const NText(.large, size: .s28),
    );
    final sortWidget = widget.isSortable
        ? ObxO(
            rx: _currentFeed,
            builder: (context, listItemsPre) {
              if (listItemsPre is YoutiPieListSorterMixin) {
                final listItems = listItemsPre as YoutiPieListSorterMixin;
                final selectedSort = listItems.customSort ?? listItems.itemsSort.firstWhereEff((e) => e.initiallySelected);
                return NamidaPopupWrapper(
                  childrenDefault: () => listItems.itemsSort.map(
                    (s) {
                      return NamidaPopupItem(
                        icon: Broken.arrow_swap,
                        title: s.title,
                        selected: s.title == selectedSort?.title,
                        onTap: () async {
                          final currentSort = _currentSort;
                          if (currentSort!.value?.title == s.title) return;

                          final initialSort = currentSort.value;

                          _isLoadingCurrentFeed.value = true;
                          currentSort.value = s;

                          final didFetch = await listItems.fetchWithNewSort(sort: s, details: ExecuteDetails.kForceRequest);
                          if (currentSort.value?.title != s.title) return; // if interrupted

                          _isLoadingCurrentFeed.value = false;

                          if (didFetch) {
                            if (mounted) _currentFeed.refresh();
                          } else {
                            currentSort.value = initialSort;
                          }
                        },
                      );
                    },
                  ),
                  child: Row(
                    mainAxisSize: .min,
                    children: [
                      const NIcon(
                        Broken.arrow_swap,
                        size: 12.0,
                        color: NColors.secondary,
                      ),
                      const SizedBox(width: 4.0),
                      ObxO(
                        rx: _currentSort!,
                        builder: (context, sort) => NamidaText(
                          sort?.title ?? selectedSort?.title ?? '?',
                          style: NText.small,
                          color: NColors.secondary,
                        ),
                      ),
                    ],
                  ),
                );
              }
              return const SizedBox();
            },
          )
        : null;
    final refreshIconWidget = ObxO(
      rx: _refreshButtonShown,
      builder: (context, value) => value
          ? YoutubeMainPageHeaderIconButton(
              icon: Broken.refresh,
              onPressed: _fetchFeed,
            )
          : const SizedBox(),
    );

    Widget header =
        widget.headerBuilder?.call(_currentFeed, refreshIconWidget) ??
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: sortWidget != null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        headerTitle,
                        const SizedBox(height: 2.0),
                        sortWidget,
                      ],
                    )
                  : headerTitle,
            ),
            const SizedBox(width: 12.0),
            refreshIconWidget,
            if (widget.headerTrailing != null) widget.headerTrailing!,
            if (searchBoxManager != null)
              YoutubeMainPageHeaderIconButton(
                icon: Broken.filter_search,
                onPressed: searchBoxManager.toggleSearchBoxVisibility,
              ),
            if (widget.onHeaderTap != null) const SizedBox(width: 12.0),
            if (widget.onHeaderTap != null) const Icon(Broken.arrow_right_3),
          ],
        );
    const headerMaxHorizontalPadding = 16.0;
    const headerMaxVerticalPadding = 16.0;

    if (widget.onHeaderTap != null) {
      final paddingHalf = widget.headerPadding != null
          ? widget.headerPadding! / 2
          : const EdgeInsets.symmetric(
              horizontal: headerMaxHorizontalPadding / 2,
              vertical: headerMaxVerticalPadding / 2,
            );
      header = Padding(
        padding: paddingHalf,
        child: header,
      );
      header = NamidaInkWell(
        onTap: widget.onHeaderTap,
        margin: paddingHalf,
        child: header,
      );
    } else {
      final padding = widget.headerPadding != null
          ? widget.headerPadding!
          : const EdgeInsets.symmetric(
              horizontal: headerMaxHorizontalPadding,
              vertical: headerMaxVerticalPadding,
            );

      header = Padding(
        padding: padding,
        child: header,
      );
    }

    final pagePadding = EdgeInsets.only(top: widget.topPadding, bottom: widget.bottomPadding ?? Dimensions.globalBottomPaddingTotal);

    final EdgeInsets firstPadding;
    final EdgeInsets lastPadding;
    if (widget.isHorizontal) {
      firstPadding = const EdgeInsets.only(left: 12.0);
      lastPadding = const EdgeInsets.only(right: 12.0);
    } else {
      firstPadding = EdgeInsets.only(top: pagePadding.top);
      lastPadding = EdgeInsets.only(bottom: pagePadding.bottom);
    }

    Widget page = PullToRefreshWidget(
      state: this,
      controller: _controller,
      onRefresh: widget.onPullToRefresh == null
          ? _fetchFeedSilent
          : () => Future.wait([
              _fetchFeedSilent(),
              widget.onPullToRefresh!(),
            ]),
      child: ObxO(
        rx: YoutubeAccountController.membership.userMembershipTypeGlobal,
        builder: (context, membership) => ObxO(
          rx: YoutubeAccountController.current.activeAccountChannel,
          builder: (context, activeAccountChannel) {
            Widget? blockedPage;
            if (widget.operation.requiresAccount) {
              if (activeAccountChannel == null) {
                blockedPage = const YoutubeSignInRequiredPage();
              } else if (YoutubeAccountController.operationBlockedByMembership(widget.operation, membership)) {
                blockedPage = _BlockedPage(
                  icon: Broken.ticket_star,
                  title: lang.operationRequiresMembership(name: MembershipType.cutie.name, operation: widget.operation.toText()),
                  subtitle: lang.yourCurrentMembershipIs(name: (membership ?? MembershipType.unknown).name),
                  buttonIcon: Broken.money_3,
                  buttonText: lang.membershipManage,
                  onButtonTap: const YoutubeManageSubscriptionPage().navigate,
                  secondaryText: lang.learnMore,
                  onSecondaryTap: AppDocsLinks.MEMBERSHIP.launch,
                );
              }
            }

            return blockedPage != null
                ? Padding(
                    padding: pagePadding,
                    child: SuperSmoothListView(
                      shrinkWrap: true,
                      children: [
                        if (widget.pageHeader != null) widget.pageHeader!,
                        Align(
                          alignment: Alignment.centerLeft,
                          child: header,
                        ),
                        const SizedBox(height: 24.0),
                        blockedPage,
                      ],
                    ),
                  )
                : ObxO(
                    rx: _isLoadingCurrentFeed,
                    builder: (context, isLoadingCurrentFeed) => ObxO(
                      rx: _currentFeed,
                      builder: (context, listItems) {
                        return LazyLoadListView(
                          onReachingEnd: _fetchFeedNext,
                          scrollController: _controller,
                          listview: (controller) {
                            final customScrollView = SmoothCustomScrollView(
                              scrollDirection: widget.isHorizontal ? Axis.horizontal : Axis.vertical,
                              controller: controller,
                              slivers: [
                                if (!widget.isHorizontal && widget.pageHeader != null)
                                  SliverToBoxAdapter(
                                    child: widget.pageHeader,
                                  ),
                                SliverPadding(padding: firstPadding),
                                if (!widget.isHorizontal)
                                  SliverToBoxAdapter(
                                    child: header,
                                  ),
                                if (searchBoxManager != null && !widget.isHorizontal)
                                  SliverToBoxAdapter(
                                    child: ObxO(
                                      rx: searchBoxManager.searchBoxVisible,
                                      builder: (context, searchBoxVisible) => AnimatedShow(
                                        show: searchBoxVisible,
                                        duration: const Duration(milliseconds: 250),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                                          child: Row(
                                            children: [
                                              const SizedBox(width: 12.0),
                                              Expanded(
                                                child: SizedBox(
                                                  height: 42.0,
                                                  child: CustomTextField(
                                                    focusNode: searchBoxManager.searchFocusNode,
                                                    textFieldController: searchBoxManager.searchController,
                                                    textFieldHintText: widget.searchHintText ?? '',
                                                    onTextFieldValueChanged: searchBoxManager.updateSearchQuery,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6.0),
                                              NamidaIconButton(
                                                onPressed: searchBoxManager.onSearchCloseButtonPressed,
                                                icon: Broken.close_circle,
                                              ),
                                              const SizedBox(width: 8.0),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                isLoadingCurrentFeed
                                    ? SliverToBoxAdapter(
                                        child: ShimmerWrapper(
                                          transparent: widget.transparentShimmer,
                                          shimmerEnabled: true,
                                          child: SuperSmoothListView.builder(
                                            scrollDirection: widget.isHorizontal ? Axis.horizontal : Axis.vertical,
                                            padding: EdgeInsets.zero,
                                            physics: const NeverScrollableScrollPhysics(),
                                            itemCount: 15,
                                            shrinkWrap: true,
                                            itemBuilder: (_, _) {
                                              return widget.dummyCard;
                                            },
                                          ),
                                        ),
                                      )
                                    : listItems == null
                                    ? const SliverToBoxAdapter()
                                    : widget.sliverListBuilder?.call(listItems, widget.itemBuilder, widget.dummyCard) ?? _buildDefaultSliverList(listItems),
                                SliverToBoxAdapter(
                                  child: ObxO(
                                    rx: _isLoadingNext,
                                    builder: (context, isLoadingNext) => isLoadingNext
                                        ? const Padding(
                                            padding: EdgeInsets.all(12.0),
                                            child: Center(
                                              child: LoadingIndicator(),
                                            ),
                                          )
                                        : const SizedBox(),
                                  ),
                                ),
                                SliverPadding(padding: lastPadding),
                              ],
                            );
                            return widget.isHorizontal
                                ? Column(
                                    children: [
                                      if (widget.pageHeader != null) widget.pageHeader!,
                                      SizedBox(height: widget.topPadding),
                                      header,
                                      SizedBox(
                                        height: widget.horizontalHeight,
                                        child: customScrollView,
                                      ),
                                    ],
                                  )
                                : customScrollView;
                          },
                        );
                      },
                    ),
                  );
          },
        ),
      ),
    );

    if (!widget.isHorizontal) {
      page = NamidaScrollbar(
        controller: _controller,
        child: BackgroundWrapper(
          child: page,
        ),
      );
    }

    return page;
  }
}

class YoutubeMainPageHeaderIconButton extends StatelessWidget {
  final IconData icon;
  final void Function() onPressed;
  final String Function()? tooltip;

  const YoutubeMainPageHeaderIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    return NamidaIconButton(
      horizontalPadding: 6.0,
      icon: icon,
      iconSize: 22.0,
      iconColor: NColors.defaultIcon(),
      tooltip: tooltip,
      onPressed: onPressed,
    );
  }
}

class YoutubeSignInRequiredPage extends StatelessWidget {
  const YoutubeSignInRequiredPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _BlockedPage(
      icon: Broken.profile_circle,
      title: lang.signInYouNeedAccountToViewPage,
      subtitle: null,
      buttonIcon: Broken.user_edit,
      buttonText: lang.manageYourAccounts,
      onButtonTap: const YoutubeAccountManagePage().navigate,
    );
  }
}

class _BlockedPage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final IconData buttonIcon;
  final String buttonText;
  final void Function() onButtonTap;
  final String? secondaryText;
  final void Function()? onSecondaryTap;

  const _BlockedPage({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonIcon,
    required this.buttonText,
    required this.onButtonTap,
    this.secondaryText,
    this.onSecondaryTap,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    final secondaryText = this.secondaryText;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24.0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              NIcon(
                icon,
                size: 64.0,
                color: NColors.defaultIcon(opacity: 0.7),
              ),
              const SizedBox(height: 16.0),
              NamidaText(
                title,
                style: NText.large,
                textAlign: TextAlign.center,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 6.0),
                NamidaText(
                  subtitle,
                  style: NText.small,
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 20.0),
              NamidaInkWellButton(
                sizeMultiplier: 1.2,
                icon: buttonIcon,
                text: buttonText,
                onTap: onButtonTap,
              ),
              if (secondaryText != null) ...[
                const SizedBox(height: 6.0),
                NamidaInkWellButton(
                  bgColor: Colors.transparent,
                  sizeMultiplier: 0.9,
                  icon: Broken.export_1,
                  text: secondaryText,
                  onTap: onSecondaryTap,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
