#!/usr/bin/env python
"""从一张 PNG 生成全平台图标（Windows .ico / Android mipmap）。

换 logo 的做法：
    1. 把新图覆盖 `branding/logo.png`（建议 ≥512×512、正方形、透明背景）；
    2. 在项目根目录运行 `python tool/gen_icons.py`；
    3. `flutter build windows` / `flutter build apk`。

生成物（都会写入仓库，属于"源"而非构建产物）：
    windows/runner/resources/app_icon.ico       多尺寸 ICO（16/24/32/48/64/128/256）
    android/app/src/main/res/mipmap-*/ic_launcher.png   48/72/96/144/192
    assets/branding/logo.png                    同步一份给 App 内的品牌头显示

只依赖 Pillow。
"""

from __future__ import annotations

import shutil
import sys
from pathlib import Path

from PIL import Image

APP = Path(__file__).resolve().parent.parent
SRC = APP / "branding" / "logo.png"
ICO = APP / "windows" / "runner" / "resources" / "app_icon.ico"
ANDROID_RES = APP / "android" / "app" / "src" / "main" / "res"
ASSET = APP / "assets" / "branding" / "logo.png"

ICO_SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]

ANDROID_SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}


def load_square(path: Path) -> Image.Image:
    if not path.exists():
        sys.exit(f"[x] 找不到源图：{path}")
    img = Image.open(path).convert("RGBA")
    if img.width != img.height:
        side = max(img.width, img.height)
        canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
        canvas.paste(img, ((side - img.width) // 2, (side - img.height) // 2), img)
        print(f"[i] 源图不是正方形（{img.width}x{img.height}）→ 居中补透明到 {side}x{side}")
        img = canvas
    if img.width < 256:
        print(f"[!] 源图只有 {img.width}px，放大到 256 会糊；想清晰请换 ≥512 的图")
    return img


def write_ico(img: Image.Image) -> None:
    ICO.parent.mkdir(parents=True, exist_ok=True)
    # Pillow 的 ICO 保存会按 sizes 逐级缩放
    img.save(ICO, format="ICO", sizes=ICO_SIZES)
    print(f"[ok] {ICO.relative_to(APP)}  ({ICO.stat().st_size} B, {len(ICO_SIZES)} 个尺寸)")


def write_android(img: Image.Image) -> None:
    for folder, px in ANDROID_SIZES.items():
        target = ANDROID_RES / folder / "ic_launcher.png"
        target.parent.mkdir(parents=True, exist_ok=True)
        img.resize((px, px), Image.LANCZOS).save(target, format="PNG")
        print(f"[ok] {target.relative_to(APP)}  ({px}x{px})")


def sync_asset() -> None:
    ASSET.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SRC, ASSET)
    print(f"[ok] {ASSET.relative_to(APP)}")


def main() -> None:
    img = load_square(SRC)
    write_ico(img)
    write_android(img)
    sync_asset()
    print("\n完成。改完记得重新 build（Windows 的 ico 是编译期嵌进 exe 的）。")


if __name__ == "__main__":
    main()