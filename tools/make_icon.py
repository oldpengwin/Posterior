#!/usr/bin/env python3
"""Build Posterior's app icon from the supplied master mark.

The master is a rounded-square presentation on black. iOS supplies its own
icon mask, so the outer black corners are replaced with the mark's edge colour
and the result is cropped to an opaque square. The original master is kept.
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "Brand" / "Posterior-Mark-Source.png"
BRAND = ROOT / "Brand"
APPICON = ROOT / "App" / "Resources" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon-1024.png"
MARK = ROOT / "App" / "Resources" / "Assets.xcassets" / "PosteriorMark.imageset" / "PosteriorMark.png"

# Measured from the supplied 1254 px master.
CROP = (56, 55, 1197, 1196)
EDGE_COLOUR = (18, 48, 45)


def main() -> None:
    image = Image.open(SOURCE).convert("RGB")
    image = image.crop(CROP)

    # The master's four corners are the black presentation background outside
    # the rounded square. Fill only that connected exterior; the mark's own
    # dark rim stays untouched. iOS applies the real system mask.
    for corner in ((0, 0), (image.width - 1, 0), (0, image.height - 1), (image.width - 1, image.height - 1)):
        ImageDraw.floodfill(image, corner, EDGE_COLOUR, thresh=28)

    icon = image.resize((1024, 1024), Image.Resampling.LANCZOS)
    icon.save(APPICON, optimize=True)

    BRAND.mkdir(parents=True, exist_ok=True)
    icon.save(BRAND / "Posterior-Icon-1024.png", optimize=True)
    icon.resize((512, 512), Image.Resampling.LANCZOS).save(
        BRAND / "Posterior-Icon-512.png", optimize=True
    )

    MARK.parent.mkdir(parents=True, exist_ok=True)
    icon.resize((512, 512), Image.Resampling.LANCZOS).save(MARK, optimize=True)

    print(f"wrote {APPICON}")
    print(f"wrote {BRAND / 'Posterior-Icon-1024.png'}")
    print(f"wrote {MARK}")


if __name__ == "__main__":
    main()
