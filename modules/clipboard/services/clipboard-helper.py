#!/usr/bin/env python3
import io
import json
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

CACHE_DIR = Path.home() / ".cache" / "cliphist" / "thumbnails"
PINS_FILE = Path.home() / ".local" / "share" / "caelestia" / "clipboard" / "pins.json"

RE_BINARY = re.compile(r"\[\[\s*binary\s+data\s+([^\]]+)\]\]")
RE_DIMS = re.compile(r"(\d+x\d+)")
RE_SIZE = re.compile(r"([\d\.]+\s*[KMGT]?i?B)", re.IGNORECASE)
RE_FMT = re.compile(r"\b(png|jpe?g|webp|gif)\b", re.IGNORECASE)
CODE_TOKENS_MULTILINE = ("{", "}", "const ", "def ", "import ", "class ", "=>", "$ ", "sudo ")
CODE_TOKENS_LONG = ("{", "}", ";", "()")
EMOTICONS = {":D", "xD", "XD", ":')", ":'D", ":)", ";)", ":(", ":P", ":-)", ";-)", "<3"}


def resolve_emoji_file() -> Path | None:
    import glob
    import importlib.util

    try:
        spec = importlib.util.find_spec("caelestia")
        if spec and spec.origin:
            candidate = Path(spec.origin).parent / "data" / "emojis.txt"
            if candidate.is_file():
                return candidate
    except Exception:
        pass

    for pattern in (
        "/usr/lib/python*/site-packages/caelestia/data/emojis.txt",
        "/usr/local/lib/python*/site-packages/caelestia/data/emojis.txt",
        str(Path.home() / ".local/lib/python*/site-packages/caelestia/data/emojis.txt"),
    ):
        for match in sorted(glob.glob(pattern), reverse=True):
            candidate = Path(match)
            if candidate.is_file():
                return candidate
    return None


def load_pins():
    if PINS_FILE.exists():
        try:
            return json.loads(PINS_FILE.read_text())
        except Exception:
            return []
    return []


def get_list(limit=1000):
    try:
        raw_list = subprocess.check_output(["cliphist", "list"]).decode("utf-8", errors="replace").splitlines()
    except Exception:
        return []

    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    cache_str = str(CACHE_DIR)
    try:
        cached_thumbs = set(os.listdir(CACHE_DIR))
    except OSError:
        cached_thumbs = set()

    pinned_ids = {p.get("id") for p in load_pins() if "id" in p}
    items = []

    slice_target = raw_list if (not limit or limit <= 0) else raw_list[:limit]
    for line in slice_target:
        parts = line.split("\t", 1)
        if len(parts) < 2:
            continue
        item_id, preview = parts[0].strip(), parts[1]

        if preview.startswith("[[ binary data"):
            match = RE_BINARY.search(preview)
            raw_details = match.group(1).strip() if match else preview
            thumb_name = f"{item_id}.png"
            thumb = f"{cache_str}/{thumb_name}" if thumb_name in cached_thumbs else ""

            dim_match = RE_DIMS.search(raw_details)
            size_match = RE_SIZE.search(raw_details)
            fmt_match = RE_FMT.search(raw_details)

            dims = dim_match.group(1).replace("x", " × ") if dim_match else ""
            size = size_match.group(1) if size_match else ""
            fmt = fmt_match.group(1).upper() if fmt_match else "IMAGE"

            tags = [x for x in (dims, size, fmt) if x]
            details = " • ".join(tags) if tags else raw_details

            items.append({
                "id": item_id,
                "type": "image",
                "title": f"Image ({dims or size})",
                "details": details,
                "thumb": thumb,
                "pinned": item_id in pinned_ids,
            })
        else:
            text = preview.strip()
            is_url = text.startswith(("http://", "https://"))
            is_code = (
                ("\n" in text and any(sym in text for sym in CODE_TOKENS_MULTILINE))
                or (len(text) > 40 and any(sym in text for sym in CODE_TOKENS_LONG))
            )
            item_type = "url" if is_url else ("code" if is_code else "text")

            items.append({
                "id": item_id,
                "type": item_type,
                "title": text,
                "details": f"{len(text)} chars",
                "thumb": "",
                "pinned": item_id in pinned_ids,
            })

    return items


def _generate_one_thumb(item_id: str) -> tuple[str, str]:
    thumb_path = CACHE_DIR / f"{item_id}.png"
    if thumb_path.exists():
        return item_id, str(thumb_path)
    try:
        from PIL import Image

        raw_bytes = subprocess.check_output(["cliphist", "decode", item_id], stderr=subprocess.DEVNULL)
        with Image.open(io.BytesIO(raw_bytes)) as img:
            img = img.convert("RGBA")
            img.thumbnail((360, 240), Image.Resampling.LANCZOS)
            tmp_path = CACHE_DIR / f".{item_id}.{os.getpid()}.tmp.png"
            img.save(tmp_path, "PNG")
            os.replace(tmp_path, thumb_path)
        return item_id, str(thumb_path)
    except Exception:
        return item_id, ""


def generate_thumbs(item_ids: list[str]):
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    # Deduplicate while preserving order (most recent first)
    seen = set()
    unique_ids = []
    for i in item_ids:
        if i and i not in seen:
            seen.add(i)
            unique_ids.append(i)

    if not unique_ids:
        return

    with ThreadPoolExecutor(max_workers=4) as pool:
        futures = [pool.submit(_generate_one_thumb, item_id) for item_id in unique_ids]
        for fut in as_completed(futures):
            item_id, thumb = fut.result()
            if thumb:
                print(json.dumps({"id": item_id, "thumb": thumb}), flush=True)


def copy_item(item_id):
    try:
        decoded = subprocess.check_output(["cliphist", "decode", item_id])
        subprocess.run(["wl-copy"], input=decoded)
        return True
    except Exception:
        return False


def copy_text(text):
    try:
        subprocess.run(["wl-copy"], input=text.encode("utf-8"))
        return True
    except Exception:
        return False


def delete_item(item_id):
    try:
        subprocess.run(["cliphist", "delete"], input=f"{item_id}\t\n".encode(), check=True)
        thumb = CACHE_DIR / f"{item_id}.png"
        thumb.unlink(missing_ok=True)
        return True
    except Exception:
        return False


def parse_emoji_desc(char, desc):
    words = desc.split()
    if not words:
        return char, ""
    clean_words = []
    emoticons = []
    for w in words:
        if w in EMOTICONS:
            emoticons.append(w)
        else:
            clean_words.append(w)
    if len(clean_words) <= 4:
        title = " ".join(clean_words)
        tags = " ".join(emoticons)
    else:
        title = " ".join(clean_words[:4])
        tags = " ".join(emoticons + clean_words[4:])
    return title.capitalize(), tags


def get_emojis(query="", limit=2000):
    emoji_file = resolve_emoji_file()
    if not emoji_file or not emoji_file.exists():
        return []

    results = []
    q_words = query.strip().lower().split()

    with open(emoji_file, "r", encoding="utf-8", errors="replace") as f:
        lines = [line.strip() for line in f if line.strip()]

    if not q_words:
        # On empty search: show handy symbols first, followed by all Unicode emojis
        selected_lines = lines[0:23] + lines[49:]
        slice_target = selected_lines if (not limit or limit <= 0) else selected_lines[:limit]
        for line in slice_target:
            parts = line.split(None, 1)
            char = parts[0]
            desc = parts[1] if len(parts) > 1 else ""
            title, tags = parse_emoji_desc(char, desc)
            results.append({
                "char": char,
                "title": title,
                "tags": tags,
            })
    else:
        for line in lines:
            line_lower = line.lower()
            if all(w in line_lower for w in q_words):
                parts = line.split(None, 1)
                char = parts[0]
                desc = parts[1] if len(parts) > 1 else ""
                title, tags = parse_emoji_desc(char, desc)
                results.append({
                    "char": char,
                    "title": title,
                    "tags": tags,
                })
                if limit and limit > 0 and len(results) >= limit:
                    break

    return results


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] == "list":
        limit = int(sys.argv[2]) if len(sys.argv) > 2 else 1000
        print(json.dumps(get_list(limit)))
    elif sys.argv[1] == "thumbs":
        generate_thumbs(sys.argv[2:])
    elif sys.argv[1] == "copy" and len(sys.argv) > 2:
        copy_item(sys.argv[2])
    elif sys.argv[1] == "copy-text" and len(sys.argv) > 2:
        copy_text(sys.argv[2])
    elif sys.argv[1] == "delete" and len(sys.argv) > 2:
        delete_item(sys.argv[2])
    elif sys.argv[1] == "emojis":
        query = sys.argv[2] if len(sys.argv) > 2 else ""
        limit = int(sys.argv[3]) if len(sys.argv) > 3 else 2000
        print(json.dumps(get_emojis(query, limit)))
