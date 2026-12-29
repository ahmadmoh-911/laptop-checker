"""Embeds the Arabic font in src/report.src.html and writes ../report.html.

Needs the font files once:  npm pack @fontsource/ibm-plex-sans-arabic
then unpack so that src/fonts/ holds the *-normal.woff2 files.
"""
import base64
import pathlib

HERE = pathlib.Path(__file__).parent
RANGES = {
    "arabic": "U+0600-06FF,U+0750-077F,U+0870-088E,U+0890-0891,U+0897-08E1,U+08E3-08FF,U+200C-200E,"
              "U+2010-2011,U+204F,U+2E41,U+FB50-FDFF,U+FE70-FE74,U+FE76-FEFC",
    "latin": "U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+2000-206F,U+20AC,U+2122,"
             "U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD",
}
css = ""
for weight in (400, 600, 700):
    for subset, rng in RANGES.items():
        raw = (HERE / "fonts" / f"ibm-plex-sans-arabic-{subset}-{weight}-normal.woff2").read_bytes()
        css += (f"@font-face{{font-family:'Plex Arabic';font-style:normal;font-weight:{weight};font-display:swap;"
                f"src:url(data:font/woff2;base64,{base64.b64encode(raw).decode()}) format('woff2');unicode-range:{rng}}}\n")
page = (HERE / "report.src.html").read_text(encoding="utf-8").replace("/*FONTS*/", css)
(HERE.parent / "report.html").write_text(page, encoding="utf-8")
print("report.html", len(page) // 1024, "KB")
