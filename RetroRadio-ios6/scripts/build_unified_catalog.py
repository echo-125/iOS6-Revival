#!/usr/bin/env python3
"""Build compact unified China catalog (Resources/catalog_cn.json) for RetroRadio v1.2.

Merges (read-only):
  - RetroRadio-ios6/Resources/seed_stations.json
  - RetroRadio-ios6/Resources/chinese_catalog.json
  - TuningLab/Resources/stations.json

Guarantees:
  - 34 provinces/municipalities/SARs/Taiwan all non-empty
  - Normalized URL deduplication
  - Fast-stream CDN priority (non-HLS direct -> fast China CDN -> other HLS -> slow qtfm)
  - Mainland pure-ASCII/legacy pinyin station names (e.g. ShikiachwangMusicRadio) demoted
  - Compact short JSON keys to minimize iPhone 4s A5 parse time & memory
"""
import json
import os
import re
import subprocess
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
RR_ROOT = os.path.dirname(SCRIPT_DIR)
REPO_ROOT = os.path.dirname(RR_ROOT)

SEED_PATH = os.path.join(RR_ROOT, "Resources", "seed_stations.json")
CN_PATH = os.path.join(RR_ROOT, "Resources", "chinese_catalog.json")
TL_CN_PATH = os.path.join(REPO_ROOT, "TuningLab", "Resources", "stations.json")
OUT_PATH = os.path.join(RR_ROOT, "Resources", "catalog_cn.json")

# Known dead / unauthorized upstream hosts excluded from the unified catalog
URL_HOST_BLACKLIST = (
    "live.fm891.net",  # HTTP 401 unauthorized (M2 audit)
)

PROVINCE_TO_REGION = {
    "北京": "华北", "天津": "华北", "河北": "华北", "山西": "华北", "内蒙古": "华北",
    "辽宁": "东北", "吉林": "东北", "黑龙江": "东北",
    "上海": "华东", "江苏": "华东", "浙江": "华东", "安徽": "华东",
    "福建": "华东", "江西": "华东", "山东": "华东", "台湾": "华东",
    "河南": "华中", "湖北": "华中", "湖南": "华中",
    "广东": "华南", "广西": "华南", "海南": "华南", "香港": "华南", "澳门": "华南",
    "重庆": "西南", "四川": "西南", "贵州": "西南", "云南": "西南", "西藏": "西南",
    "陕西": "西北", "甘肃": "西北", "青海": "西北", "宁夏": "西北", "新疆": "西北",
}

ALL_34_PROVINCES = sorted(PROVINCE_TO_REGION.keys())
NON_MAINLAND_PROVINCES = {"全国", "香港", "台湾", "澳门"}

PROVINCE_ALIAS = {
    "中国台湾": "台湾",
    "中国香港": "香港",
    "中国澳门": "澳门",
    "中央": "全国",
    "其他": "全国",
    "": "全国",
}

CJK_RE = re.compile(r"[\u4e00-\u9fff]")

VALID_CATEGORIES = ["音乐", "新闻", "交通", "经济", "文艺", "生活", "外语", "民族", "农村", "体育", "国家台", "综合"]


def norm_url(url):
    u = (url or "").strip().lower()
    while u.endswith("/"):
        u = u[:-1]
    return u


def clean_str(val):
    if val is None:
        return ""
    return str(val).strip()


def norm_province(prov, name=""):
    p = clean_str(prov)
    p = PROVINCE_ALIAS.get(p, p)
    if p in PROVINCE_TO_REGION or p == "全国":
        return p
    # Try prefix match (e.g. 广东省 -> 广东)
    for k in ALL_34_PROVINCES:
        if p.startswith(k):
            return k
    if name:
        for k in ALL_34_PROVINCES:
            if k in name:
                return k
    return "全国"


def infer_category(cat, tags, name=""):
    c = clean_str(cat)
    if c in VALID_CATEGORIES:
        return c
    blob = " ".join([c, clean_str(tags), clean_str(name)])
    for kw in ["交通", "新闻", "音乐", "经济", "文艺", "生活", "体育", "农村", "民族", "外语"]:
        if kw in blob:
            return kw
    return "综合"


def is_hls_url(url, hls_flag=None):
    if hls_flag is not None:
        return bool(hls_flag)
    return ".m3u8" in (url or "").lower()


def is_mainland_pinyin_name(name, province):
    if province in NON_MAINLAND_PROVINCES:
        return False
    n = clean_str(name)
    if not n:
        return False
    return CJK_RE.search(n) is None


def cdn_tier(url, hls):
    low = (url or "").lower()
    if not hls:
        return 0
    if any(h in low for h in ("ngcdn", "myalicdn", "cnr.cn", "xmcdn.com")):
        return 1
    if any(h in low for h in ("akamaized.net", "akamaihd.net", "cri.cn", "cgtn.com")):
        return 2
    if any(h in low for h in ("lhttp.qtfm.cn", "ls.qingting.fm", "ls-hw.qtfm.cn")):
        return 4
    return 3


def sort_key(item):
    pinyin_penalty = 1 if item["_pinyin"] else 0
    tier = cdn_tier(item["u"], bool(item.get("h", 0)))
    no_fav = 0 if item.get("f") else 1
    not_seed = 0 if item.get("s") else 1
    br = int(item.get("b", 0))
    return (pinyin_penalty, tier, not_seed, no_fav, -min(br, 320), item["n"])


def merge_entry(existing, incoming):
    # Prefer non-empty metadata, Chinese name over ASCII, seed flag, favicon, altURLs
    if not existing.get("f") and incoming.get("f"):
        existing["f"] = incoming["f"]
    if existing["_pinyin"] and not incoming["_pinyin"]:
        existing["n"] = incoming["n"]
        existing["_pinyin"] = False
    if incoming.get("s"):
        existing["s"] = 1
    if (not existing.get("b")) and incoming.get("b"):
        existing["b"] = incoming["b"]
    if (not existing.get("t")) and incoming.get("t"):
        existing["t"] = incoming["t"]
    if existing.get("p") == "全国" and incoming.get("p") != "全国":
        existing["p"] = incoming["p"]
        existing["r"] = incoming["r"]
        existing["_pinyin"] = is_mainland_pinyin_name(existing["n"], existing["p"])
    if existing.get("c") in ("", "综合") and incoming.get("c") not in ("", "综合"):
        existing["c"] = incoming["c"]
    if not existing.get("k") and incoming.get("k"):
        existing["k"] = incoming["k"]
    alts = set(existing.get("a") or [])
    for au in incoming.get("a") or []:
        if au and norm_url(au) != norm_url(existing["u"]):
            alts.add(au)
    if alts:
        existing["a"] = sorted(alts)[:3]
    # Keep priority provenance
    existing["_priority"] = min(existing["_priority"], incoming["_priority"])


def to_entry(raw, source_name, priority):
    url = clean_str(raw.get("url") or raw.get("streamURL") or raw.get("url_resolved"))
    if not url or not (url.startswith("http://") or url.startswith("https://")):
        return None
    low_url = url.lower()
    if any(bad in low_url for bad in URL_HOST_BLACKLIST):
        return None
    name = clean_str(raw.get("name")) or "未命名电台"
    cc = clean_str(raw.get("countryCode") or raw.get("countrycode")).upper()
    if source_name == "seed" and cc and cc != "CN" and cc not in ("HK", "TW", "MO"):
        # Foreign seed stations belong to seed_stations.json / world_stations.json
        return None
    prov = norm_province(raw.get("province"), name)
    region = PROVINCE_TO_REGION.get(prov, "全国")
    # Preserve explicit national tag from TuningLab
    if clean_str(raw.get("region")) == "全国":
        prov = "全国"
        region = "全国"
    hls = is_hls_url(url, raw.get("hls"))
    codec = clean_str(raw.get("codec")).upper()
    if not codec or codec == "UNKNOWN":
        codec = "HLS" if hls else "MP3"
    bitrate = 0
    try:
        bitrate = int(raw.get("bitrate") or 0)
    except (TypeError, ValueError):
        bitrate = 0
    fav = clean_str(raw.get("favicon") or raw.get("faviconURL"))
    tags = clean_str(raw.get("tags"))
    cat = infer_category(raw.get("category"), tags, name)
    sid = clean_str(raw.get("id") or raw.get("stationUUID") or raw.get("stationuuid"))
    alts = []
    for a in raw.get("altURLs") or []:
        au = clean_str(a)
        if au and norm_url(au) != norm_url(url):
            alts.append(au)
    is_seed = 1 if (raw.get("isSeed") or source_name == "seed") else 0
    entry = {
        "n": name,
        "u": url,
        "p": prov,
        "r": region,
        "c": cat,
        "_pinyin": is_mainland_pinyin_name(name, prov),
        "_priority": priority,
    }
    if sid:
        entry["id"] = sid
    if fav:
        entry["f"] = fav
    if codec and not (hls and codec == "HLS"):
        entry["k"] = codec
    if bitrate > 0:
        entry["b"] = bitrate
    if hls:
        entry["h"] = 1
    if tags:
        entry["t"] = tags
    if is_seed:
        entry["s"] = 1
    if alts:
        entry["a"] = alts[:3]
    return entry


def strip_internal(entry):
    return {k: v for k, v in entry.items() if not k.startswith("_")}


def load_chinese_catalog_source():
    if os.path.isfile(CN_PATH):
        with open(CN_PATH, "r", encoding="utf-8") as f:
            return json.load(f)
    # Fallback after M1 removed chinese_catalog.json from working tree: read from git HEAD
    rel = os.path.relpath(CN_PATH, REPO_ROOT).replace("\\", "/")
    out = subprocess.check_output(["git", "show", f"HEAD:{rel}"], cwd=REPO_ROOT)
    return json.loads(out.decode("utf-8"))


def main():
    for path in (SEED_PATH, TL_CN_PATH):
        if not os.path.isfile(path):
            print(f"FATAL: missing input {path}", file=sys.stderr)
            return 2

    with open(SEED_PATH, "r", encoding="utf-8") as f:
        seed_raw = json.load(f)
    cn_raw = load_chinese_catalog_source()
    with open(TL_CN_PATH, "r", encoding="utf-8") as f:
        tl_raw = json.load(f)

    by_url = {}

    def ingest(raw_list, source_name, priority):
        for r in raw_list:
            e = to_entry(r, source_name, priority)
            if not e:
                continue
            key = norm_url(e["u"])
            if key in by_url:
                merge_entry(by_url[key], e)
            else:
                by_url[key] = e

    # Ingest in priority order: seed -> TuningLab 34-province -> RetroRadio chinese_catalog
    ingest(seed_raw, "seed", 0)
    ingest(tl_raw.get("national", []), "tl_nat", 1)
    ingest(tl_raw.get("provinces", []), "tl_prov", 2)
    ingest(cn_raw, "cn_cat", 3)

    national = []
    by_prov = {p: [] for p in ALL_34_PROVINCES}
    for e in by_url.values():
        if e["p"] == "全国":
            national.append(e)
        else:
            by_prov.setdefault(e["p"], []).append(e)

    # Sort national and each province with fast-stream CDN priority & pinyin demotion
    national.sort(key=sort_key)
    provinces_flat = []
    empty_provs = []
    pinyin_demoted = []
    for p in ALL_34_PROVINCES:
        items = by_prov.get(p, [])
        if not items:
            empty_provs.append(p)
            continue
        items.sort(key=sort_key)
        for it in items:
            if it["_pinyin"]:
                pinyin_demoted.append((p, it["n"]))
        provinces_flat.extend(items)

    # Assign compact sequential IDs where missing
    for idx, it in enumerate(national):
        if not it.get("id"):
            it["id"] = f"cn-n-{idx}"
    for idx, it in enumerate(provinces_flat):
        if not it.get("id"):
            it["id"] = f"cn-p-{idx}"

    out = {
        "v": 1,
        "national": [strip_internal(x) for x in national],
        "provinces": [strip_internal(x) for x in provinces_flat],
    }

    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with open(OUT_PATH, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))

    size = os.path.getsize(OUT_PATH)
    non_hls_nat = sum(1 for x in out["national"] if not x.get("h"))
    non_hls_prov = sum(1 for x in out["provinces"] if not x.get("h"))
    print(f"Wrote {OUT_PATH} ({size:,} bytes)")
    print(f"  national:  {len(out['national'])} (non-HLS: {non_hls_nat})")
    print(f"  provinces: {len(out['provinces'])} (non-HLS: {non_hls_prov})")
    print(f"  total:     {len(out['national']) + len(out['provinces'])}")
    print(f"  province count: {len(ALL_34_PROVINCES) - len(empty_provs)}/34")
    if empty_provs:
        print(f"FATAL: empty provinces: {empty_provs}", file=sys.stderr)
        return 1
    counts = {p: len(by_prov[p]) for p in ALL_34_PROVINCES}
    min_p = min(counts.items(), key=lambda kv: kv[1])
    max_p = max(counts.items(), key=lambda kv: kv[1])
    print(f"  min province: {min_p[0]}={min_p[1]}, max province: {max_p[0]}={max_p[1]}")
    print(f"  mainland pinyin demoted ({len(pinyin_demoted)}): {pinyin_demoted}")
    # Print top & bottom of 河北 and 黑龙江 as sanity check
    for check_p in ("河北", "黑龙江"):
        plist = [x for x in out["provinces"] if x["p"] == check_p]
        print(f"  [{check_p}] first 3: {[x['n'] for x in plist[:3]]}")
        print(f"  [{check_p}] last  4: {[x['n'] for x in plist[-4:]]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
