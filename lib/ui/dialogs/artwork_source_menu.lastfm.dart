part of 'artwork_source_menu.dart';

abstract final class _LastfmArtworksDialog {
  static final _imageSizeRegex = RegExp(r'\/i\/u\/(.+)\/');

  static void show(NetworkArtworkInfo info, {required void Function(Uint8List bytes) onPicked}) {
    final possibleArtworks = Rxn<List<String>>();
    final possibleArtworksLoading = true.obs;
    final cancelToken = CancelToken();

    info.fetchLastfmImagesUrls(cancelToken).catchError((_) => null).then(
      (value) {
        possibleArtworks.value = value;
        possibleArtworksLoading.value = false;
      },
    );

    NamidaNavigator.inst.navigateDialog(
      onDisposing: () {
        cancelToken.cancel();
        possibleArtworks.close();
        possibleArtworksLoading.close();
      },
      dialog: CustomBlurryDialog(
        title: 'Last.fm',
        actions: const [
          CancelButton(),
        ],
        child: ObxO(
          rx: possibleArtworks,
          builder: (context, urls) {
            final extraCountText = " (${urls?.length ?? 0})";
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: NamidaText(
                    lang.choose + extraCountText,
                    style: NText.medium,
                  ),
                ),
                ObxO(
                  rx: possibleArtworksLoading,
                  builder: (context, loading) => SizedBox(
                    height: context.height * 0.4,
                    width: context.width,
                    child: loading
                        ? Center(
                            child: NBuilder(
                              builder: (context, colors) => ThreeArchedCircle(
                                color: colors.onSurface.withOpacityExt(0.5),
                                size: 32.0,
                              ),
                            ),
                          )
                        : urls == null || urls.isEmpty
                        ? const Center(
                            child: NoResultsWidget(),
                          )
                        : SmoothGridView.builder(
                            padding: EdgeInsets.zero,
                            shrinkWrap: true,
                            scrollCacheExtent: const ScrollCacheExtent.viewport(3),
                            itemCount: urls.length,
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 6.0,
                              crossAxisSpacing: 4.0,
                            ),
                            itemBuilder: (context, index) {
                              final url = urls[index];
                              final proxySettings = NetworkProxyController.inst.rhttpSettings;
                              return BorderRadiusClip(
                                borderRadius: BorderRadius.circular(8.0.multipliedRadius),
                                child: FutureBuilder(
                                  future: NamidaHttp.getBytes(
                                    url,
                                    settings: proxySettings,
                                  ),
                                  builder: (context, snapshot) {
                                    final bytes = snapshot.data?.body;
                                    return CustomAnimatedSwitcher(
                                      layoutBuilder: (currentChild, previousChildren) {
                                        return Stack(
                                          alignment: Alignment.center,
                                          children: <Widget>[
                                            ...previousChildren,
                                            if (currentChild != null) Positioned.fill(child: currentChild),
                                          ],
                                        );
                                      },
                                      duration: const Duration(milliseconds: 200),
                                      child: bytes == null
                                          ? const NColoredBox(
                                              color: NColors.card,
                                            )
                                          : TapDetector(
                                              onTap: () async {
                                                NamidaNavigator.inst.closeDialog();
                                                Uint8List? fullResbytes;
                                                try {
                                                  final fullResUrl = url.replaceAll(_imageSizeRegex, '/i/u/ar0/');
                                                  final res = await NamidaHttp.getBytes(
                                                    fullResUrl,
                                                    settings: proxySettings,
                                                  );
                                                  fullResbytes = res.body;
                                                } catch (_) {}

                                                onPicked(fullResbytes ?? bytes);
                                              },
                                              child: Image.memory(bytes),
                                            ),
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
