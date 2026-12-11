#!/usr/bin/env python3
"""v1.9 合规止血：商店版构建期剥离 ChristmasWeb 残码。

Resources/ChristmasWeb/index.html 双 target 共用：内测版
先构建打包（清单对账 2135 不变），本脚本在商店版构建前
原地剥离三处残码，商店包内不再含 Last Christmas 署名/
歌词时间轴注释/死 fetch。CC-BY 署名改由应用内致谢页
可见呈现（StoreLegalPages19），不靠 HTML 注释。
剥离后断言残码字样归零，断言失败即构建失败（防复活）。
"""
import pathlib
import re
import sys

path = pathlib.Path("Resources/ChristmasWeb/index.html")
html = path.read_text(encoding="utf-8")
orig = html

# 1. 署名注释块（credits hidden in app build，含背景音乐署名残句）
html, n1 = re.subn(
    r"<!-- Folia App \(116\): credits hidden in app build.*?-->\n",
    "", html, flags=re.S)

# 2. 歌词时间轴注释块（tour-lyric real lyric timeline，含
#    last-christmas.mp3 转写说明）
html, n2 = re.subn(
    r"/\* -+ \(tour-lyric\) the real lyric timeline -+.*?\*/\n",
    "", html, flags=re.S)

# 3. 死 fetch（beat envelope 解码已 return 短路，fetch 段永不执行）
html, n3 = re.subn(
    r"return; /\* Folia App \(116\): bundled song removed.*?\n"
    r"(?:.*\n)*?.*?\.catch\(function \(\) \{ /\* synthetic fallback stays \*/ \}\);\n",
    "return; /* store build: bundled song removed, synthetic envelope */\n",
    html)

for kw in ("last-christmas", "Last Christmas", "J.Fla"):
    if kw in html:
        print(f"FAIL: {kw!r} still present after strip")
        sys.exit(1)
if (n1, n2, n3) != (1, 1, 1):
    print(f"FAIL: strip counts credits={n1} timeline={n2} fetch={n3}, want 1/1/1")
    sys.exit(1)
path.write_text(html, encoding="utf-8")
print(f"stripped credits={n1} timeline={n2} fetch={n3} "
      f"bytes {len(orig.encode())} -> {len(html.encode())}")
