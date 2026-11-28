#!/usr/bin/env python3
"""Проверка сглаживания шрифтов после деплоя роли wayland (см. tasks 3.1).

Рендерит тестовую строку через pango/cairo на белом фоне и убеждается, что
в растре нет цветных субпиксельных пикселей (все пиксели текста - оттенки
серого). Запускать на целевом хосте от имени обычного пользователя:

    python3 check_font_render.py [--font "Ubuntu 10"] [--out /tmp/font-check.png]

Выход: 0 - сглаживание серое (OK), 1 - найдены цветные пиксели (LCD-фильтр
включён), 2 - ошибка окружения.
"""
import argparse
import sys

try:
    import cairo
    import gi
    gi.require_version("Pango", "1.0")
    gi.require_version("PangoCairo", "1.0")
    from gi.repository import Pango, PangoCairo
except ImportError as exc:  # pragma: no cover - окружение хоста
    print(f"environment error: {exc}", file=sys.stderr)
    sys.exit(2)

TEXT = "Проверка шрифта abcdefgh 0123456789"


def render(font, scale=4):
    width, height = 700, 60
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, width * scale, height * scale)
    ctx = cairo.Context(surf)
    ctx.scale(scale, scale)
    ctx.set_source_rgb(1, 1, 1)
    ctx.paint()
    layout = PangoCairo.create_layout(ctx)
    layout.set_font_description(Pango.FontDescription(font))
    layout.set_text(TEXT, -1)
    ctx.move_to(20, 18)
    ctx.set_source_rgb(0, 0, 0)
    PangoCairo.show_layout(ctx, layout)
    return surf, layout.get_pixel_extents()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--font", default="Ubuntu 10")
    parser.add_argument("--out", default="/tmp/font-check.png")
    args = parser.parse_args()

    surf, (ink, logic) = render(args.font)
    surf.write_to_png(args.out)

    buf = surf.get_data()
    stride = surf.get_stride()
    colored = dark = 0
    for row in range(surf.get_height()):
        base = row * stride
        for col in range(surf.get_width()):
            b, g, r = buf[base + col * 4], buf[base + col * 4 + 1], buf[base + col * 4 + 2]
            if max(r, g, b) - min(r, g, b) > 20:
                colored += 1
            if r + g + b < 300:
                dark += 1

    print(f"font={args.font!r} logical={logic.width}x{logic.height} "
          f"ink={ink.width}x{ink.height} dark={dark} colored={colored}")
    if colored:
        print("FAIL: найдены цветные субпиксельные пиксели (LCD-фильтр активен)", file=sys.stderr)
        sys.exit(1)
    print("OK: сглаживание серое, субпиксельного растра нет")


if __name__ == "__main__":
    main()
