import 'package:flutter/material.dart';

import 'package:window_manager/window_manager.dart';

import 'package:namida/base/audio_handler.dart';
import 'package:namida/class/lyrics_style.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/platform/window_manager/window_manager.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/window_controller.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/lyrics_karaoke_text.dart';
import 'package:namida/ui/widgets/lyrics_settings.dart';
import 'package:namida/ui/widgets/lyrics_style_builder.dart';
import 'package:namida/ui/widgets/simple_lyrics_line.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';

// by claude
class MiniLyricsWindow extends StatefulWidget {
  const MiniLyricsWindow({super.key});

  @override
  State<MiniLyricsWindow> createState() => _MiniLyricsWindowState();
}

class _MiniLyricsWindowState extends State<MiniLyricsWindow> {
  bool _hovering = false;
  bool _locked = false;

  void _toggleLock() => setState(() => _locked = !_locked);

  void _setHovering(bool value) {
    if (_hovering != value && mounted) setState(() => _hovering = value);
  }

  void _exit() => WindowController.instance?.exitMiniLyricsMode();

  Future<void> _customize() async {
    final window = WindowController.instance;
    if (window == null || !window.inMiniLyricsMode) return;
    await window.exitMiniLyricsMode();
    await NamidaNavigator.inst.navigateDialog(
      dialog: LyricsSettingsDialog(
        miniPreview: const _MiniLyricsPanel(preview: true),
        previewHeight: settings.extra.miniLyricsWindowBounds.value?.height ?? NamidaWindowManager.kMiniLyricsDefaultSize.height,
      ),
    );
    await window.enterMiniLyricsMode();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: _locked ? null : (_) => _setHovering(true),
      onExit: _locked ? null : (_) => _setHovering(false),
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: _locked ? null : (_) => windowManager.startDragging(),
              onDoubleTap: _locked ? null : _exit,
              child: const _MiniLyricsPanel(),
            ),
          ),
          if (_locked)
            Positioned(
              top: 4.0,
              right: 4.0,
              child: NDecoratedBox(
                decoration: (colors) => BoxDecoration(color: colors.scaffold, shape: BoxShape.circle),
                child: NamidaIconButton(
                  padding: const EdgeInsets.all(7.0),
                  icon: Broken.lock,
                  iconSize: 16.0,
                  tooltip: () => lang.unlock,
                  onPressed: _toggleLock,
                ),
              ),
            )
          else ...[
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 6.0),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: _hovering
                        ? _MiniLyricsControls(
                            onCustomize: _customize,
                            onExit: _exit,
                            onLock: _toggleLock,
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            const _ResizeGrip(ResizeEdge.left),
            const _ResizeGrip(ResizeEdge.right),
            const _ResizeGrip(ResizeEdge.top),
            const _ResizeGrip(ResizeEdge.bottom),
            const _ResizeGrip(ResizeEdge.topLeft),
            const _ResizeGrip(ResizeEdge.topRight),
            const _ResizeGrip(ResizeEdge.bottomLeft),
            const _ResizeGrip(ResizeEdge.bottomRight),
          ],
        ],
      ),
    );
  }
}

class _ResizeGrip extends StatelessWidget {
  final ResizeEdge edge;

  const _ResizeGrip(this.edge);

  static const _thickness = 6.0;
  static const _cornerSize = 12.0;

  @override
  Widget build(BuildContext context) {
    final (alignment, width, height, cursor) = switch (edge) {
      ResizeEdge.left => (Alignment.centerLeft, _thickness, double.infinity, SystemMouseCursors.resizeLeftRight),
      ResizeEdge.right => (Alignment.centerRight, _thickness, double.infinity, SystemMouseCursors.resizeLeftRight),
      ResizeEdge.top => (Alignment.topCenter, double.infinity, _thickness, SystemMouseCursors.resizeUpDown),
      ResizeEdge.bottom => (Alignment.bottomCenter, double.infinity, _thickness, SystemMouseCursors.resizeUpDown),
      ResizeEdge.topLeft => (Alignment.topLeft, _cornerSize, _cornerSize, SystemMouseCursors.resizeUpLeftDownRight),
      ResizeEdge.topRight => (Alignment.topRight, _cornerSize, _cornerSize, SystemMouseCursors.resizeUpRightDownLeft),
      ResizeEdge.bottomLeft => (Alignment.bottomLeft, _cornerSize, _cornerSize, SystemMouseCursors.resizeUpRightDownLeft),
      ResizeEdge.bottomRight => (Alignment.bottomRight, _cornerSize, _cornerSize, SystemMouseCursors.resizeUpLeftDownRight),
    };
    return Positioned.fill(
      child: Align(
        alignment: alignment,
        child: SizedBox(
          width: width,
          height: height,
          child: MouseRegion(
            cursor: cursor,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => windowManager.startResizing(edge),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniLyricsPanel extends StatelessWidget {
  final bool preview;

  const _MiniLyricsPanel({this.preview = false});

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final borderColor = isDark ? const Color.fromARGB(120, 90, 90, 90) : const Color.fromARGB(60, 20, 20, 20);
    return LyricsStyleBuilder(
      view: LyricsView.mini,
      builder: (context, resolved) {
        final mini = settings.miniLyrics.value;
        final showBorder = mini.opacity > 0.0 && mini.border;
        return NDecoratedBox(
          decoration: (colors) => BoxDecoration(
            color: (resolved.background ?? colors.scaffold).withOpacityExt(mini.opacity),
            borderRadius: BorderRadius.circular(mini.radius),
            border: showBorder ? Border.all(color: borderColor) : null,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
            child: _MiniLyricsText(preview: preview, resolved: resolved),
          ),
        );
      },
    );
  }
}

class _MiniLyricsText extends StatelessWidget {
  final bool preview;
  final ResolvedLyricsStyle resolved;

  const _MiniLyricsText({required this.preview, required this.resolved});

  @override
  Widget build(BuildContext context) {
    final defaultColor = MiniLyricsSettings.foreground(context.isDarkMode);
    return Obx(
      (context) {
        final mini = settings.miniLyrics.valueR;
        final scale = mini.style.scale ?? settings.fontScaleFactor.valueR;
        final media = MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale.clampDouble(LyricsStyle.minScale, LyricsStyle.maxScale)));
        if (!preview && Lyrics.inst.currentLyricsLRC.valueR == null) {
          return MediaQuery(
            data: media,
            child: _MiniLyricsNoSyncedText(color: resolved.active ?? defaultColor),
          );
        }
        final style = resolved.apply(
          NText.medium
              .of(context)
              .copyWith(
                fontSize: 17.0,
                fontWeight: FontWeight.w600,
                color: defaultColor,
                height: SimpleLyricsLineWidget.lineHeightFactor,
              ),
          applyScale: false,
        );
        final karaoke = LyricsEffects.of(mini.effects ?? settings.lyricsEffectsLine.valueR);
        return MediaQuery(
          data: media,
          child: SimpleLyricsLineWidget.mini(
            preview: preview,
            textAlign: mini.style.align ?? TextAlign.center,
            textStyle: style,
            layout: mini.layout,
            karaokeEffects: karaoke.forStyle(mini.style),
            inactiveColor: resolved.inactive,
          ),
        );
      },
    );
  }
}

class _MiniLyricsNoSyncedText extends StatelessWidget {
  final Color color;

  const _MiniLyricsNoSyncedText({required this.color});

  @override
  Widget build(BuildContext context) {
    return Obx(
      (context) {
        final item = Player.inst.currentItem.valueR;
        YoutubeInfoController.utils.lazyInfoRefresh.valueR;
        final title =
            item?.execute(
              selectable: (finalItem) => finalItem.track.title,
              youtubeID: (finalItem) => YoutubeInfoController.utils.getVideoNameSyncLazy(finalItem.id) ?? '',
            ) ??
            '';
        return LayoutBuilder(
          builder: (context, constraints) => FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: constraints.maxWidth,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title.isNotEmpty)
                    NamidaText(
                      title,
                      style: const NText(.medium, size: .s15, weight: FontWeight.w600),
                      color: NColors.fixed(color),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.fade,
                    ),
                  NamidaText(
                    lang.noSyncedLyrics,
                    style: const NText(.small, size: .s12),
                    color: NColors.fixed(color.withOpacityExt(0.6)),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MiniLyricsControls extends StatefulWidget {
  final VoidCallback onCustomize;
  final VoidCallback onExit;
  final VoidCallback onLock;

  const _MiniLyricsControls({
    required this.onCustomize,
    required this.onExit,
    required this.onLock,
  });

  @override
  State<_MiniLyricsControls> createState() => _MiniLyricsControlsState();
}

class _MiniLyricsControlsState extends State<_MiniLyricsControls> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final color = NColors.fixed(MiniLyricsSettings.foreground(context.isDarkMode));
    final playback = !settings.miniLyrics.value.hideControls;

    Widget button(IconData icon, String tooltip, VoidCallback onPressed) {
      return NamidaIconButton(
        horizontalPadding: 6.0,
        iconSize: 18.0,
        iconColor: color,
        icon: icon,
        tooltip: () => tooltip,
        onPressed: onPressed,
      );
    }

    return NDecoratedBox(
      decoration: (colors) => BoxDecoration(
        color: colors.scaffold,
        borderRadius: BorderRadius.circular(14.0),
      ),
      child: Padding(
        padding: const EdgeInsets.all(6.0),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_expanded) ...[
                if (playback) ...[
                  button(Broken.previous, lang.previous, () => Player.inst.previous().ignoreError()),
                  button(Broken.next, lang.next, () => Player.inst.next().ignoreError()),
                ],
                button(Broken.lock, lang.lockMiniLyricsWindow, widget.onLock),
                button(Broken.setting_4, lang.customizations, widget.onCustomize),
              ] else if (playback)
                ObxO(
                  rx: Player.inst.displayPlaying,
                  builder: (context, playing) => button(
                    playing ? Broken.pause : Broken.play,
                    playing ? lang.pause : lang.play,
                    () => Player.inst.togglePlayPause().ignoreError(),
                  ),
                ),
              if (!_expanded) button(Broken.maximize_3, lang.miniLyricsWindow, widget.onExit),
              button(
                _expanded ? Broken.arrow_right : Broken.more,
                _expanded ? lang.showLess : lang.more,
                () => setState(() => _expanded = !_expanded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
