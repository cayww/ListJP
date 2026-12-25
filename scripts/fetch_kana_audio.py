#!/usr/bin/env python3
"""下载 Kana Sounds（CC BY 4.0）的 147 条五十音真人录音，放进 Sources/NihonList/Resources。

来源：https://huggingface.co/datasets/arsalan-anwari/kana-sounds
（录音出自 FUN Japanese Learning 片假名课程，许可见 THIRD_PARTY_NOTICES.md 第 4 节）

产物命名：
  - 五十音表用 104 条（清音 46、浊音 20、半浊音 5、拗音 33）→ kana-<原文件名>.mp3
    其中 ぢ / づ 与 しゃ / ちゃ / じゃ 行沿用原录音的训令式文件名：di / du / sya / cya / zya
  - 43 条片假名外来音 → kana-tokushon-<原文件名>.mp3
"""

from __future__ import annotations

import os
import sys
import time
import urllib.error
import urllib.request

HF = "https://huggingface.co/datasets/arsalan-anwari/kana-sounds/resolve/main"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sources", "NihonList", "Resources")

# 以下名字与数据集 audio/<group>/<name>.mp3 一一对应
SEION = """
a i u e o
ka ki ku ke ko
sa shi su se so
ta chi tsu te to
na ni nu ne no
ha hi fu he ho
ma mi mu me mo
ya yu yo
ra ri ru re ro
wa wo n
""".split()

DAKUON = "ga gi gu ge go za ji zu ze zo da di du de do ba bi bu be bo".split()
HANDAKUON = "pa pi pu pe po".split()
YOON = """
kya kyu kyo sya syu syo cya cyu cyo nya nyu nyo hya hyu hyo
mya myu myo rya ryu ryo gya gyu gyo zya zyu zyo bya byu byo pya pyu pyo
""".split()
TOKUSHON = """
ye kye nye hye wi we wo kwa kwi kwe kwo gwa gwi gwe gwo si she zi je
ti tu tyu che tsa tsi tse tso di du dyu fa fi fe fo fyu fyo va vi vu ve vo vyu vyo
""".split()

GROUPS = [
    ("seion", SEION, "kana-"),
    ("dakuon", DAKUON, "kana-"),
    ("handakuon", HANDAKUON, "kana-"),
    ("yoon", YOON, "kana-"),
    ("tokushon", TOKUSHON, "kana-tokushon-"),
]

EXPECTED = {"seion": 46, "dakuon": 20, "handakuon": 5, "yoon": 33, "tokushon": 43}


def download(url: str, dest: str) -> None:
    for attempt in range(1, 5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "NihonList-kana-audio-fetch"})
            with urllib.request.urlopen(req, timeout=60) as resp:
                data = resp.read()
            if len(data) < 512 or not (data[:3] == b"ID3" or data[0] == 0xFF):
                raise ValueError(f"not an mp3 ({len(data)} bytes)")
            tmp = dest + ".part"
            with open(tmp, "wb") as f:
                f.write(data)
            os.replace(tmp, dest)
            return
        except (urllib.error.URLError, TimeoutError, ValueError, OSError) as e:
            print(f"  retry {attempt}: {url} -> {e}", file=sys.stderr)
            time.sleep(2 * attempt)
    raise SystemExit(f"failed to download {url}")


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    total = 0
    for group, names, prefix in GROUPS:
        assert len(names) == EXPECTED[group] == len(set(names)), f"bad {group} list: {len(names)}"
        for name in names:
            dest = os.path.join(OUT, f"{prefix}{name}.mp3")
            url = f"{HF}/audio/{group}/{name}.mp3"
            download(url, dest)
            total += 1
        print(f"{group}: {len(names)} clips")
    print(f"done: {total} clips -> {os.path.normpath(OUT)}")


if __name__ == "__main__":
    main()
