"""Gera o ícone do Caixa Fácil: carteira branca sobre o verde do tema (#168A57)."""
from PIL import Image, ImageDraw, ImageFont
import os

GREEN = (22, 138, 87, 255)
GREEN_DARK = (13, 99, 61, 255)
WHITE = (255, 255, 255, 255)
BASE = os.path.join(os.path.dirname(__file__), "..")


def draw_glyph(d, cx, cy, scale, color=WHITE):
    """Carteira estilizada centrada em (cx, cy); scale = largura da carteira."""
    w, h = scale, scale * 0.72
    x0, y0, x1, y1 = cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2
    r = scale * 0.14
    d.rounded_rectangle([x0, y0, x1, y1], radius=r, fill=color)
    # aba superior (cartão saindo)
    d.rounded_rectangle([x0 + w * 0.08, y0 - h * 0.16, x1 - w * 0.18, y0 + h * 0.18],
                        radius=r * 0.7, fill=color)
    # bolso com fecho
    px0, py0 = x1 - w * 0.42, cy - h * 0.20
    d.rounded_rectangle([px0, py0, x1, cy + h * 0.20], radius=r * 0.8, fill=GREEN)
    dot = scale * 0.055
    d.ellipse([px0 + w * 0.10 - dot, cy - dot, px0 + w * 0.10 + dot, cy + dot], fill=WHITE)
    # R$ no corpo
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
                                  int(scale * 0.30))
        d.text((x0 + w * 0.10, cy), "R$", font=font, fill=GREEN, anchor="lm")
    except Exception:
        pass


def icon(size, adaptive_foreground=False):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if adaptive_foreground:
        draw_glyph(d, size / 2, size / 2, size * 0.52)
    else:
        # fundo verde com leve degradê vertical
        for y in range(size):
            t = y / size
            c = tuple(int(GREEN[i] + (GREEN_DARK[i] - GREEN[i]) * t) for i in range(3)) + (255,)
            d.line([(0, y), (size, y)], fill=c)
        draw_glyph(d, size / 2, size / 2, size * 0.62)
    return img


if __name__ == "__main__":
    icon(1024).save(os.path.join(BASE, "assets", "icone-1024.png"))
    densities = {"mdpi": (48, 108), "hdpi": (72, 162), "xhdpi": (96, 216),
                 "xxhdpi": (144, 324), "xxxhdpi": (192, 432)}
    for name, (legacy, fg) in densities.items():
        folder = os.path.join(BASE, "android", "app", "src", "main", "res", f"mipmap-{name}")
        os.makedirs(folder, exist_ok=True)
        icon(legacy).save(os.path.join(folder, "ic_launcher.png"))
        icon(fg, adaptive_foreground=True).save(os.path.join(folder, "ic_launcher_foreground.png"))
    print("ícones gerados")
