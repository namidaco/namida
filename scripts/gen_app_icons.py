# by claude
"""Generates the android, ios, macos and windows app icons from the launcher icons in assets/.

Silhouettes have no edge of their own, so they sit on a set color instead of their edge color. Round icons that were
cut from a bigger image fill the whole shape from that image instead (on android and ios).

android: each alternate icon becomes an adaptive icon. Its background is a slight gradient made from the edge color.
Its art is cut into a circle as the foreground (full square icons fill the whole shape instead), and silhouettes stay
whole. Themed icons use the default monochrome glyph. The default icon keeps its own hand made layers.
Debug builds and the snapshot clone get every icon again with a vector pill badge on top of the foreground, in their own
source sets so the release apk stays untouched.

ios: ios masks its own rounded square and refuses transparency, so each icon is laid on its background color.

macos: macos draws the shape as is, so its icon keeps the transparency inside the standard margin.

windows: each alternate icon becomes an .ico embedded in the exe after the default one, so explorer keeps showing the
default for the exe itself. Round art is cut into a full circle like the default icon, and silhouettes sit on a
gradient circle. Each resource id comes from the icon name. The runner reads them from the generated app_icons.h.

    python scripts/gen_app_icons.py
"""

import colorsys
import functools
import json
import re
import zlib
from pathlib import Path

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ICONS_ENUM = ROOT / 'lib/controller/platform/namida_channel/namida_channel_base.dart'
DEFAULT_ICON = 'namida'

SILHOUETTE_BACKGROUNDS = {
    'glowy': (14, 24, 48),
    'monet': (52, 56, 92),
    'retro': (18, 14, 22),
    'space': (181, 29, 2),
}
# -- the bigger image each round asset was cut from, and the box it was cut at, so the app icon matches the round asset
FULL_BLEED_SOURCES = {
    'jellyda': ('assets/jellyda/jellyda_v2.webp', (517, 106, 1262, 851)),
    'namiween': ('assets/disposables/namiween_original/namiween.jpg', (179, 79, 1131, 1031)),
    'yukida': ('assets/disposables/yukida_original/yukida.webp', (139, 14, 1073, 948)),
}
FULL_SQUARE_ICONS = {'cutsie'}
TOP_LEFT_LIGHTNESS_FACTOR = 1.1
BOTTOM_RIGHT_LIGHTNESS_FACTOR = 0.8
CIRCLE_MASK_SUPERSAMPLE = 4

ANDROID_SRC = ROOT / 'android/app/src'
ANDROID_RES = ANDROID_SRC / 'main/res'
ANDROID_ADAPTIVE_FOLDER = 'mipmap-anydpi-v26'
ANDROID_ADAPTIVE_DIR = ANDROID_RES / ANDROID_ADAPTIVE_FOLDER
ANDROID_BACKGROUND_DIR = ANDROID_RES / 'drawable'
# -- source set: badge text. debug is picked up by name, gradle adds snapshot for the clone
ANDROID_BADGES = {'debug': 'DEV', 'snapshot': 'BETA'}
ANDROID_BADGE_NAME = 'ic_launcher_badge'
ANDROID_BADGE_FONT = ROOT / 'assets/fonts/LexendDeca/LexendDeca-ExtraBold.ttf'
ANDROID_BADGE_COLOR = (240, 226, 204)
ANDROID_BADGE_TEXT_COLOR = (74, 52, 36)
ANDROID_BADGE_CENTER_Y_DP = 78.5
ANDROID_BADGE_HEIGHT_DP = 11.5
ANDROID_BADGE_FONT_DP = 7.5
ANDROID_BADGE_PADDING_DP = 5
ANDROID_DENSITIES = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
ANDROID_LAYER_DP = 108
# -- launchers show only this center part
ANDROID_VISIBLE_DP = 72
ANDROID_CIRCLE_DP = 64
ANDROID_SILHOUETTE_DP = 58
ANDROID_WEBP_QUALITY = 90

IOS_ASSETS = ROOT / 'ios/Runner/Assets.xcassets'
IOS_SIZE = 1024
# -- the art fills this much of the ios square, the rest is the background color
IOS_ART_RATIO = 0.86
IOS_DARK_APPEARANCE = {'appearance': 'luminosity', 'value': 'dark'}

MACOS_ICONSET = ROOT / 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
# -- macos big sur grid: the shape is 824 of 1024
MACOS_ART_RATIO = 824 / 1024
MACOS_SIZES = [16, 32, 64, 128, 256, 512, 1024]

WINDOWS_RUNNER = ROOT / 'windows/runner'
WINDOWS_RESOURCES = WINDOWS_RUNNER / 'resources'
WINDOWS_ICONS_HEADER = WINDOWS_RUNNER / 'app_icons.h'
WINDOWS_ICONS_RC = WINDOWS_RUNNER / 'app_icons.rc2'
# -- the biggest ico size, and the size Image.linear_gradient makes
WINDOWS_SIZE = 256
WINDOWS_ICO_SIZES = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]
# -- ids come from the icon names cuz shortcuts store exe,-id. above IDI_APP_ICON (101) so the exe keeps the default
WINDOWS_RESOURCE_ID_FIRST = 1000
WINDOWS_RESOURCE_ID_COUNT = 30000
WINDOWS_SILHOUETTE_RATIO = ANDROID_SILHOUETTE_DP / ANDROID_VISIBLE_DP


def read_icons() -> dict[str, str]:
    text = ICONS_ENUM.read_text(encoding='utf-8')
    block = text.split('enum NamidaAppIcons {', 1)[1].split(';', 1)[0]
    return dict(re.findall(r'^\s*(\w+)\("([^"]+)"', block, re.MULTILINE))


def cropped_art(path: Path) -> Image.Image:
    image = Image.open(path).convert('RGBA')
    alpha = image.getchannel('A')
    bbox = alpha.getbbox()
    return image.crop(bbox)


def edge_color(image: Image.Image) -> tuple[int, int, int]:
    """average of the opaque pixels on the outer ring of the art."""
    width, height = image.size
    pixels = image.load()
    ring = max(2, min(width, height) // 40)
    total = [0, 0, 0]
    count = 0
    for y in range(height):
        for x in range(width):
            r, g, b, a = pixels[x, y]
            if a < 200:
                continue
            is_ring = False
            for dx, dy in ((ring, 0), (-ring, 0), (0, ring), (0, -ring)):
                nx, ny = x + dx, y + dy
                if nx < 0 or ny < 0 or nx >= width or ny >= height or pixels[nx, ny][3] < 200:
                    is_ring = True
                    break
            if not is_ring:
                continue
            total[0] += r
            total[1] += g
            total[2] += b
            count += 1
    if count == 0:
        return (0, 0, 0)
    return (total[0] // count, total[1] // count, total[2] // count)


def fit(art: Image.Image, side: int) -> Image.Image:
    width, height = art.size
    scale = side / max(width, height)
    fitted_width = max(1, round(width * scale))
    fitted_height = max(1, round(height * scale))
    return art.resize((fitted_width, fitted_height), Image.LANCZOS)


def background_color(name: str, art: Image.Image) -> tuple[int, int, int]:
    silhouette_background = SILHOUETTE_BACKGROUNDS.get(name)
    if silhouette_background:
        return silhouette_background
    small = fit(art, 256)
    return edge_color(small)


def centered_offset(canvas_side: int, image: Image.Image) -> tuple[int, int]:
    return ((canvas_side - image.width) // 2, (canvas_side - image.height) // 2)


@functools.cache
def open_source(source_path: str) -> Image.Image:
    return Image.open(ROOT / source_path).convert('RGBA')


def full_bleed_square(name: str, art_ratio: float, side_px: int) -> Image.Image:
    """the square of the source image around the cut box, where the cut box takes art_ratio of the side."""
    source_path, art_box = FULL_BLEED_SOURCES[name]
    source = open_source(source_path)
    left, top, right, bottom = art_box
    center_x = (left + right) / 2
    center_y = (top + bottom) / 2
    half_side = (right - left) / art_ratio / 2
    box = (round(center_x - half_side), round(center_y - half_side), round(center_x + half_side), round(center_y + half_side))
    square = source.crop(box)
    return square.resize((side_px, side_px), Image.LANCZOS)


def gradient_colors(base: tuple[int, int, int]) -> tuple[tuple[int, int, int], tuple[int, int, int]]:
    normalized = (c / 255 for c in base)
    hue, lightness, saturation = colorsys.rgb_to_hls(*normalized)

    def shade(factor: float) -> tuple[int, int, int]:
        shaded_lightness = min(1.0, lightness * factor)
        rgb = colorsys.hls_to_rgb(hue, shaded_lightness, saturation)
        return tuple(round(c * 255) for c in rgb)

    return shade(TOP_LEFT_LIGHTNESS_FACTOR), shade(BOTTOM_RIGHT_LIGHTNESS_FACTOR)


def circle_mask(side: int) -> Image.Image:
    big_side = side * CIRCLE_MASK_SUPERSAMPLE
    mask = Image.new('L', (big_side, big_side), 0)
    draw = ImageDraw.Draw(mask)
    draw.ellipse((0, 0, big_side - 1, big_side - 1), fill=255)
    return mask.resize((side, side), Image.LANCZOS)


def cover_square(art: Image.Image, side: int) -> Image.Image:
    scale = side / min(art.size)
    scaled_size = (round(art.width * scale), round(art.height * scale))
    scaled = art.resize(scaled_size, Image.LANCZOS)
    left = (scaled.width - side) // 2
    top = (scaled.height - side) // 2
    return scaled.crop((left, top, left + side, top + side))


def circle_art(art: Image.Image, side: int) -> Image.Image:
    square = cover_square(art, side)
    art_alpha = square.getchannel('A')
    mask = circle_mask(side)
    circle_alpha = ImageChops.multiply(art_alpha, mask)
    square.putalpha(circle_alpha)
    return square


# ---------------- android ----------------


def android_foreground_name(name: str) -> str:
    return f'ic_launcher_{name}_foreground'


def android_background_name(name: str) -> str:
    return f'ic_launcher_{name}_background'


def android_foreground(name: str, art: Image.Image, layer_px: int) -> Image.Image:
    if name in FULL_BLEED_SOURCES:
        art_ratio = ANDROID_VISIBLE_DP / ANDROID_LAYER_DP
        return full_bleed_square(name, art_ratio, layer_px)

    layer = Image.new('RGBA', (layer_px, layer_px), (0, 0, 0, 0))
    if name in SILHOUETTE_BACKGROUNDS:
        silhouette_side = round(layer_px * ANDROID_SILHOUETTE_DP / ANDROID_LAYER_DP)
        fitted = fit(art, silhouette_side)
        layer.alpha_composite(fitted, centered_offset(layer_px, fitted))
        return layer

    is_full_square = name in FULL_SQUARE_ICONS
    side_dp = ANDROID_VISIBLE_DP if is_full_square else ANDROID_CIRCLE_DP
    side = round(layer_px * side_dp / ANDROID_LAYER_DP)
    square = cover_square(art, side) if is_full_square else circle_art(art, side)
    layer.alpha_composite(square, centered_offset(layer_px, square))
    return layer


def android_hex_color(rgb: tuple[int, int, int]) -> str:
    return '#FF{:02X}{:02X}{:02X}'.format(*rgb)


def android_adaptive_name(name: str) -> str:
    return 'ic_launcher' if name == DEFAULT_ICON else f'ic_launcher_{name}'


def android_layer_refs(name: str) -> tuple[str, str]:
    if name == DEFAULT_ICON:
        return '@mipmap/ic_launcher_background', '@mipmap/ic_launcher_foreground'
    return f'@drawable/{android_background_name(name)}', f'@mipmap/{android_foreground_name(name)}'


def android_adaptive_xml(background_ref: str, foreground: str) -> str:
    return f'''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="{background_ref}"/>
  {foreground}
  <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>
</adaptive-icon>
'''


def android_foreground_xml(foreground_ref: str) -> str:
    return f'<foreground android:drawable="{foreground_ref}"/>'


def android_badged_foreground_xml(foreground_ref: str) -> str:
    return f'''<foreground>
    <layer-list>
      <item android:drawable="{foreground_ref}"/>
      <item android:drawable="@drawable/{ANDROID_BADGE_NAME}"/>
    </layer-list>
  </foreground>'''


def android_dp_number(value: float) -> str:
    fixed = f'{value:.2f}'
    return fixed.rstrip('0').rstrip('.')


@functools.cache
def android_badge_font() -> TTFont:
    return TTFont(ANDROID_BADGE_FONT)


def android_badge_text_path(text: str) -> tuple[str, float]:
    """the text glyphs as path data centered in the pill, and the pill width."""
    font = android_badge_font()
    glyph_set = font.getGlyphSet()
    cmap = font.getBestCmap()
    advances = font['hmtx']
    scale = ANDROID_BADGE_FONT_DP / font['head'].unitsPerEm
    glyph_names = [cmap[ord(char)] for char in text]
    offsets = []
    x = 0
    for glyph_name in glyph_names:
        offsets.append(x)
        x += advances[glyph_name][0]

    bounds_pen = BoundsPen(glyph_set)
    for glyph_name, offset in zip(glyph_names, offsets):
        glyph_pen = TransformPen(bounds_pen, (1, 0, 0, 1, offset, 0))
        glyph_set[glyph_name].draw(glyph_pen)
    x_min, _, x_max, _ = bounds_pen.bounds
    ink_width = (x_max - x_min) * scale

    left = ANDROID_LAYER_DP / 2 - ink_width / 2 - x_min * scale
    cap_height = font['OS/2'].sCapHeight * scale
    baseline = ANDROID_BADGE_CENTER_Y_DP + cap_height / 2
    path_pen = SVGPathPen(glyph_set, ntos=android_dp_number)
    for glyph_name, offset in zip(glyph_names, offsets):
        glyph_left = left + offset * scale
        glyph_pen = TransformPen(path_pen, (scale, 0, 0, -scale, glyph_left, baseline))
        glyph_set[glyph_name].draw(glyph_pen)
    text_path = path_pen.getCommands()
    pill_width = ink_width + ANDROID_BADGE_PADDING_DP * 2
    return text_path, pill_width


def android_pill_path(width: float) -> str:
    radius = ANDROID_BADGE_HEIGHT_DP / 2
    n = android_dp_number
    left = ANDROID_LAYER_DP / 2 - width / 2 + radius
    right = ANDROID_LAYER_DP / 2 + width / 2 - radius
    top = ANDROID_BADGE_CENTER_Y_DP - radius
    bottom = ANDROID_BADGE_CENTER_Y_DP + radius
    arc = f'A{n(radius)},{n(radius)} 0 0 1'
    return f'M{n(left)},{n(top)}H{n(right)}{arc} {n(right)},{n(bottom)}H{n(left)}{arc} {n(left)},{n(top)}Z'


def android_badge_xml(text: str) -> str:
    text_path, pill_width = android_badge_text_path(text)
    pill_path = android_pill_path(pill_width)
    return f'''<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
  android:width="{ANDROID_LAYER_DP}dp"
  android:height="{ANDROID_LAYER_DP}dp"
  android:viewportWidth="{ANDROID_LAYER_DP}"
  android:viewportHeight="{ANDROID_LAYER_DP}">
  <path android:fillColor="{android_hex_color(ANDROID_BADGE_COLOR)}" android:pathData="{pill_path}"/>
  <path android:fillColor="{android_hex_color(ANDROID_BADGE_TEXT_COLOR)}" android:pathData="{text_path}"/>
</vector>
'''


def android_background_xml(top_left: tuple[int, int, int], bottom_right: tuple[int, int, int]) -> str:
    return f'''<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android">
  <gradient android:angle="315" android:startColor="{android_hex_color(top_left)}" android:endColor="{android_hex_color(bottom_right)}"/>
</shape>
'''


def remove_android_generated() -> None:
    for old in ANDROID_ADAPTIVE_DIR.glob('ic_launcher_*.xml'):
        old.unlink()
    for old in ANDROID_BACKGROUND_DIR.glob('ic_launcher_*_background.xml'):
        old.unlink()
    for density in ANDROID_DENSITIES:
        density_dir = ANDROID_RES / f'mipmap-{density}'
        for old in density_dir.glob('ic_launcher_*_foreground.*'):
            old.unlink()


def write_android_icon(name: str, art: Image.Image, base_color: tuple[int, int, int]) -> None:
    top_left, bottom_right = gradient_colors(base_color)
    background_path = ANDROID_BACKGROUND_DIR / f'{android_background_name(name)}.xml'
    background_path.write_text(android_background_xml(top_left, bottom_right), encoding='utf-8', newline='\n')
    background_ref, foreground_ref = android_layer_refs(name)
    adaptive_path = ANDROID_ADAPTIVE_DIR / f'{android_adaptive_name(name)}.xml'
    foreground_xml = android_foreground_xml(foreground_ref)
    adaptive_xml = android_adaptive_xml(background_ref, foreground_xml)
    adaptive_path.write_text(adaptive_xml, encoding='utf-8', newline='\n')
    for density, factor in ANDROID_DENSITIES.items():
        layer_px = round(ANDROID_LAYER_DP * factor)
        layer = android_foreground(name, art, layer_px)
        foreground_path = ANDROID_RES / f'mipmap-{density}' / f'{android_foreground_name(name)}.webp'
        layer.save(foreground_path, quality=ANDROID_WEBP_QUALITY, method=6)


def write_android_badged_icons(names: list[str]) -> None:
    for source_set, text in ANDROID_BADGES.items():
        res = ANDROID_SRC / source_set / 'res'
        adaptive_dir = res / ANDROID_ADAPTIVE_FOLDER
        drawable_dir = res / 'drawable'
        adaptive_dir.mkdir(parents=True, exist_ok=True)
        drawable_dir.mkdir(parents=True, exist_ok=True)
        for old in adaptive_dir.glob('ic_launcher*.xml'):
            old.unlink()
        badge_path = drawable_dir / f'{ANDROID_BADGE_NAME}.xml'
        badge_xml = android_badge_xml(text)
        badge_path.write_text(badge_xml, encoding='utf-8', newline='\n')
        for name in names:
            background_ref, foreground_ref = android_layer_refs(name)
            foreground_xml = android_badged_foreground_xml(foreground_ref)
            adaptive_xml = android_adaptive_xml(background_ref, foreground_xml)
            adaptive_path = adaptive_dir / f'{android_adaptive_name(name)}.xml'
            adaptive_path.write_text(adaptive_xml, encoding='utf-8', newline='\n')


# ---------------- ios ----------------


def ios_icon(name: str, art: Image.Image, base_color: tuple[int, int, int]) -> Image.Image:
    if name in FULL_BLEED_SOURCES:
        square = full_bleed_square(name, 1, IOS_SIZE)
        return square.convert('RGB')

    opaque_color = base_color + (255,)
    canvas = Image.new('RGBA', (IOS_SIZE, IOS_SIZE), opaque_color)
    art_side = round(IOS_SIZE * IOS_ART_RATIO)
    fitted = fit(art, art_side)
    canvas.alpha_composite(fitted, centered_offset(IOS_SIZE, fitted))
    return canvas.convert('RGB')


def write_ios_iconset(iconset_name: str, name: str, art: Image.Image, base_color: tuple[int, int, int], has_dark_variant: bool) -> None:
    folder = IOS_ASSETS / f'{iconset_name}.appiconset'
    folder.mkdir(parents=True, exist_ok=True)
    for old in folder.glob('*.png'):
        old.unlink()
    icon = ios_icon(name, art, base_color)
    icon.save(folder / 'icon.png', optimize=True)
    image = {'filename': 'icon.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}
    images = [image]
    if has_dark_variant:
        # -- the same art fits dark mode. alternates skip it, each slot adds its own renditions to Assets.car
        images.append({**image, 'appearances': [IOS_DARK_APPEARANCE]})
    contents = {
        'images': images,
        'info': {'author': 'xcode', 'version': 1},
    }
    write_contents_json(folder, contents)


def write_contents_json(folder: Path, contents: dict) -> None:
    contents_text = json.dumps(contents, indent=2) + '\n'
    contents_path = folder / 'Contents.json'
    contents_path.write_text(contents_text, encoding='utf-8')


# ---------------- macos ----------------


def write_macos_iconset(art: Image.Image) -> None:
    MACOS_ICONSET.mkdir(parents=True, exist_ok=True)
    for old in MACOS_ICONSET.glob('*.png'):
        old.unlink()
    images = []
    for size in MACOS_SIZES:
        canvas = Image.new('RGBA', (size, size), (0, 0, 0, 0))
        art_side = round(size * MACOS_ART_RATIO)
        fitted = fit(art, art_side)
        canvas.alpha_composite(fitted, centered_offset(size, fitted))
        filename = f'app_icon_{size}.png'
        canvas.save(MACOS_ICONSET / filename, optimize=True)
        for point_size, scale in ((size, 1), (size // 2, 2)):
            if point_size in (16, 32, 128, 256, 512):
                images.append({'filename': filename, 'idiom': 'mac', 'scale': f'{scale}x', 'size': f'{point_size}x{point_size}'})
    images.sort(key=lambda e: (int(e['size'].split('x')[0]), e['scale']))
    contents = {'images': images, 'info': {'author': 'xcode', 'version': 1}}
    write_contents_json(MACOS_ICONSET, contents)


# ---------------- windows ----------------


def windows_ico_name(name: str) -> str:
    return f'app_icon_{name}.ico'


def windows_resource_define(name: str) -> str:
    return f'IDI_APP_ICON_{name.upper()}'


def windows_resource_ids(names: list[str]) -> dict[str, int]:
    ids = {}
    names_by_id = {}
    for name in names:
        name_hash = zlib.crc32(name.encode('utf-8'))
        resource_id = WINDOWS_RESOURCE_ID_FIRST + name_hash % WINDOWS_RESOURCE_ID_COUNT
        other = names_by_id.get(resource_id)
        if other:
            raise ValueError(f'windows resource id {resource_id} of "{name}" is taken by "{other}", rename one of them')
        names_by_id[resource_id] = name
        ids[name] = resource_id
    return ids


def windows_gradient(top_left: tuple[int, int, int], bottom_right: tuple[int, int, int]) -> Image.Image:
    vertical = Image.linear_gradient('L')
    horizontal = vertical.transpose(Image.Transpose.ROTATE_90)
    diagonal = ImageChops.add(vertical, horizontal, scale=2.0)
    start = Image.new('RGBA', (WINDOWS_SIZE, WINDOWS_SIZE), top_left + (255,))
    end = Image.new('RGBA', (WINDOWS_SIZE, WINDOWS_SIZE), bottom_right + (255,))
    return Image.composite(end, start, diagonal)


def windows_icon(name: str, art: Image.Image, base_color: tuple[int, int, int]) -> Image.Image:
    if name in FULL_SQUARE_ICONS:
        canvas = Image.new('RGBA', (WINDOWS_SIZE, WINDOWS_SIZE), (0, 0, 0, 0))
        fitted = fit(art, WINDOWS_SIZE)
        canvas.alpha_composite(fitted, centered_offset(WINDOWS_SIZE, fitted))
        return canvas
    if name not in SILHOUETTE_BACKGROUNDS:
        return circle_art(art, WINDOWS_SIZE)

    top_left, bottom_right = gradient_colors(base_color)
    canvas = windows_gradient(top_left, bottom_right)
    canvas.putalpha(circle_mask(WINDOWS_SIZE))
    silhouette_side = round(WINDOWS_SIZE * WINDOWS_SILHOUETTE_RATIO)
    fitted = fit(art, silhouette_side)
    canvas.alpha_composite(fitted, centered_offset(WINDOWS_SIZE, fitted))
    return canvas


def remove_windows_generated() -> None:
    for old in WINDOWS_RESOURCES.glob('app_icon_*.ico'):
        old.unlink()


def write_windows_icon(name: str, art: Image.Image, base_color: tuple[int, int, int]) -> None:
    icon = windows_icon(name, art, base_color)
    ico_sizes = [(size, size) for size in WINDOWS_ICO_SIZES]
    ico_path = WINDOWS_RESOURCES / windows_ico_name(name)
    icon.save(ico_path, format='ICO', sizes=ico_sizes)


def windows_header(names: list[str]) -> str:
    ids = windows_resource_ids(names)
    defines = '\n'.join(f'#define {windows_resource_define(name)} {ids[name]}' for name in names)
    table = '\n'.join(f'    {{"{name}", {windows_resource_define(name)}}},' for name in names)
    return f'''// generated by scripts/gen_app_icons.py
#ifndef RUNNER_APP_ICONS_H_
#define RUNNER_APP_ICONS_H_

{defines}

#ifndef RC_INVOKED
struct AppIconResource {{
  const char* key;
  int resource_id;
}};

inline constexpr AppIconResource kAppIconResources[] = {{
{table}
}};
#endif  // RC_INVOKED

#endif  // RUNNER_APP_ICONS_H_
'''


def windows_rc(names: list[str]) -> str:
    icons = '\n'.join(f'{windows_resource_define(name)} ICON "resources\\\\{windows_ico_name(name)}"' for name in names)
    return f'''// generated by scripts/gen_app_icons.py
#include "app_icons.h"

{icons}
'''


def write_windows_resources(names: list[str]) -> None:
    header = windows_header(names)
    rc = windows_rc(names)
    WINDOWS_ICONS_HEADER.write_text(header, encoding='utf-8', newline='\r\n')
    WINDOWS_ICONS_RC.write_text(rc, encoding='utf-8', newline='\r\n')


def main() -> None:
    icons = read_icons()
    remove_android_generated()
    remove_windows_generated()
    for name, asset in icons.items():
        art = cropped_art(ROOT / asset)
        base_color = background_color(name, art)
        is_default = name == DEFAULT_ICON
        if not is_default:
            write_android_icon(name, art, base_color)
            write_windows_icon(name, art, base_color)
        iconset_name = 'AppIcon' if is_default else name
        write_ios_iconset(iconset_name, name, art, base_color, has_dark_variant=is_default)
        print(f'{name}: android, windows, ios {iconset_name}')
    names = list(icons)
    write_android_badged_icons(names)
    badged_text = ', '.join(ANDROID_BADGES)
    print(f'android badged: {badged_text}')
    default_art = cropped_art(ROOT / icons[DEFAULT_ICON])
    write_macos_iconset(default_art)
    print('macos AppIcon')
    alternates = [name for name in icons if name != DEFAULT_ICON]
    write_windows_resources(alternates)
    print('windows app_icons.h, app_icons.rc2')
    alternates_text = ' '.join(alternates)
    print(f'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "{alternates_text}"')


if __name__ == '__main__':
    main()
