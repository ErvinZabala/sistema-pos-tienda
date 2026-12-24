"""Dibuja el logo (toldo de tienda + cámara) y todos los íconos de Android.

Uso: python tool/logo.py   (necesita Pillow)
"""
from pathlib import Path

from PIL import Image, ImageDraw

GREEN, YELLOW, WHITE = (11, 90, 65), (255, 206, 58), (255, 255, 255)
ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"
S = 40  # píxeles por unidad; el lienzo adaptable de Android mide 108


def mark(mono=False):
    """El dibujo sobre fondo transparente, en el lienzo de 108 x 108."""
    im = Image.new("RGBA", (108 * S, 108 * S))
    d = ImageDraw.Draw(im)
    clear = (0, 0, 0, 0)

    def box(x0, y0, x1, y1):
        return [round(v * S) for v in (x0, y0, x1, y1)]

    # Cuerpo: la tienda, que también es la cámara.
    d.rounded_rectangle(box(32, 46, 76, 78), 5.5 * S, fill=WHITE)
    # Lente
    d.ellipse(box(45.5, 57, 62.5, 74), fill=clear if mono else GREEN)
    d.ellipse(box(49, 60.5, 59, 70.5), fill=WHITE if mono else YELLOW)
    # Toldo: franjas con punta redonda, más ancho abajo que arriba.
    n, top, left, y0, y1 = 5, 34.0, 28.0, 31.0, 47.0
    wt, wb = (108 - 2 * top) / n, (108 - 2 * left) / n
    if mono:  # separa el toldo del cuerpo
        d.rectangle(box(27, 46, 81, 53.6), fill=clear)
    for i in range(n):
        c = WHITE if i % 2 else YELLOW
        if mono:
            c = WHITE
        gap = 0.7 if mono else 0
        a, b = left + i * wb + gap, left + (i + 1) * wb - gap
        if not mono and i % 2:
            # sombra fina para que lo blanco no se pierda en el cuerpo
            d.pieslice(box(a, y1 - wb / 2, b, y1 + wb / 2 + 1.3), 0, 180, fill=GREEN)
        elif not mono:
            d.pieslice(box(a, y1 - wb / 2, b, y1 + wb / 2 + 1.3), 0, 180, fill=GREEN)
        d.polygon(
            [(round(x * S), round(y * S)) for x, y in (
                (top + i * wt + gap, y0), (top + (i + 1) * wt - gap, y0),
                (b, y1), (a, y1))],
            fill=c,
        )
        d.pieslice(box(a, y1 - wb / 2, b, y1 + wb / 2), 0, 180, fill=c)
    return im


def small(im, px):
    return im.resize((px, px), Image.LANCZOS)


def full(m, radius):
    """Ícono completo con fondo verde (celulares viejos y repositorio)."""
    crop = m.crop([18 * S, 18 * S, 90 * S, 90 * S])
    size = crop.width
    mask = Image.new("L", crop.size)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size - 1, size - 1], radius * size, fill=255)
    out = Image.new("RGBA", crop.size)
    out.paste(Image.new("RGBA", crop.size, GREEN + (255,)), mask=mask)
    out.alpha_composite(crop)
    return out


def main():
    m, mono = mark(), mark(mono=True)
    for name, k in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
        folder = RES / f"mipmap-{name}"
        small(m, round(108 * k)).save(folder / "ic_launcher_foreground.png")
        small(mono, round(108 * k)).save(folder / "ic_launcher_monochrome.png")
        small(full(m, 0.22), round(48 * k)).save(folder / "ic_launcher.png")
    small(full(m, 0.22), 512).save(ROOT / "assets/logo.png")


if __name__ == "__main__":
    main()
