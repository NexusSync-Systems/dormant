#!/usr/bin/env python3
"""Seznam verzí (appcast.xml) pro Sparkle. Volá ho vydej.sh.

    appcast.py CHANGELOG.md VERZE URL_DMG DELKA EDDSA_PODPIS MIN_MACOS RELEASE-NOTES.md > appcast.xml
    appcast.py --kontrola CHANGELOG.md RELEASE-NOTES.md VERZE

Poznámky k vydání bere ze sekce `## VERZE` v CHANGELOG.md (česky) a v RELEASE-NOTES.md
(anglicky) a převede je na jednoduché HTML (odstavce, seznamy, `kód`, **tučně**). Sparkle
v okně s aktualizací ukáže tu, která odpovídá jazyku uživatele (`xml:lang`, docs/EN-SPEC.md).
Podpis celého souboru přidá až `sign_update`. `--kontrola` jen ověří, že obě sekce existují
(vydej.sh ji volá před sestavením).
"""
import email.utils
import html
import re
import sys


def sekce(changelog, verze):
    radky, uvnitr = [], False
    with open(changelog, encoding="utf-8") as f:
        for r in f:
            if r.startswith("## "):
                if uvnitr:
                    break
                uvnitr = r[3:].split()[0] == verze
                continue
            if uvnitr:
                radky.append(r.rstrip("\n"))
    return radky


def inline(t):
    t = html.escape(t, quote=False)
    t = re.sub(r"`([^`]+)`", r"<code>\1</code>", t)
    return re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", t)


def na_html(radky):
    casti, seznam = [], False
    for r in radky + [""]:
        s = r.strip()
        polozka = s.startswith("- ")
        pokracovani = seznam and s and r.startswith("  ") and not polozka
        if seznam and not polozka and not pokracovani:
            casti.append("</ul>")
            seznam = False
        if polozka:
            if not seznam:
                casti.append("<ul>")
                seznam = True
            casti.append("<li>" + inline(s[2:]) + "</li>")
        elif pokracovani:
            casti[-1] = casti[-1][: -len("</li>")] + " " + inline(s) + "</li>"
        elif s.startswith("#"):
            casti.append("<h3>" + inline(s.lstrip("#").strip()) + "</h3>")
        elif s:
            casti.append("<p>" + inline(s) + "</p>")
    return "\n".join(casti).replace("]]>", "]]&gt;")


def appcast(verze, url, delka, podpis, min_macos, popisy, datum=None):
    """`popisy` = [(jazyk, html), …]; víc jazyků dostane každý svůj `xml:lang`."""
    datum = datum or email.utils.formatdate(usegmt=True)
    popis = "".join(
        f'      <description xml:lang="{jazyk}"><![CDATA[\n{html_popis}\n      ]]></description>\n'
        for jazyk, html_popis in popisy)
    return f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Dormant</title>
    <link>https://nexusstack.eu/dormant</link>
    <language>cs</language>
    <item>
      <title>Dormant {html.escape(verze)}</title>
      <pubDate>{datum}</pubDate>
      <sparkle:version>{html.escape(verze)}</sparkle:version>
      <sparkle:shortVersionString>{html.escape(verze)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{html.escape(min_macos)}</sparkle:minimumSystemVersion>
{popis}      <enclosure url="{html.escape(url)}" length="{int(delka)}" type="application/octet-stream" sparkle:edSignature="{html.escape(podpis)}"/>
    </item>
  </channel>
</rss>"""


def poznamky(changelog, anglicke, verze):
    """Česká a anglická sekce verze, nebo konec s chybou, když některá chybí."""
    vysledek = []
    for jazyk, soubor in (("cs", changelog), ("en", anglicke)):
        radky = sekce(soubor, verze)
        if not any(r.strip() for r in radky):
            sys.exit(f"V {soubor} chybí sekce ## {verze}.")
        vysledek.append((jazyk, na_html(radky)))
    return vysledek


def main(argv):
    if len(argv) == 5 and argv[1] == "--kontrola":
        poznamky(argv[2], argv[3], argv[4])
        return
    if len(argv) != 8:
        sys.exit(__doc__)
    changelog, verze, url, delka, podpis, min_macos, anglicke = argv[1:]
    popisy = poznamky(changelog, anglicke, verze)
    if not url.startswith(("https://", "http://127.0.0.1", "http://localhost")):
        sys.exit(f"Adresa DMG musí být https: {url}")
    print(appcast(verze, url, delka, podpis, min_macos, popisy))


if __name__ == "__main__":
    main(sys.argv)
