#!/usr/bin/env python3
"""Redraws docs/images from pictures.html. Needs: pip install playwright && playwright install chromium"""
from pathlib import Path
from playwright.sync_api import sync_playwright

art = Path(__file__).resolve().parent
out = art.parent / "docs" / "images"
pictures = [("banner", None, 2), ("social", None, 1)] + [
    (name, theme, 2) for name in ("window", "format", "cable", "slowdown") for theme in ("light", "dark")]

out.mkdir(parents=True, exist_ok=True)
with sync_playwright() as p:
    browser = p.chromium.launch()
    for name, theme, scale in pictures:
        page = browser.new_page(viewport={"width": 1300, "height": 800}, device_scale_factor=scale)
        page.goto(f"{(art / 'pictures.html').as_uri()}?picture={name}&theme={theme or 'light'}")
        page.evaluate("document.fonts.ready")
        file = out / (f"{name}-{theme}.png" if theme else f"{name}.png")
        page.locator("#stage > *").screenshot(path=file, omit_background=True)
        print(file.relative_to(art.parent), file.stat().st_size // 1000, "KB")
        page.close()
    browser.close()
