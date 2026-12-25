#!/usr/bin/env python3
"""Build RetroRadio Chinese seed + catalog from public open-source station lists.

Sources (all public, personal-listening only):
  - haoweigem/china-radio (data/stations.json, 1188 CN stations)
  - fanmingming/live (radio/m3u/fm.m3u)
  - junguler/m3u-radio-music-playlists (radio-mixer/China.m3u)
  - goolguy007/radioer (bjmobile.m3u, filtered to audio)
  - Radio Browser API (de1.api.radio-browser.info, countrycode=CN/TW/HK/MO)
"""
import concurrent.futures
import json
import os
import re
import ssl
import sys
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
SRC = os.path.join(ROOT, '.theos', 'chinese_sources')
RES = os.path.join(ROOT, 'Resources')
TIMEOUT = 7

CTX = ssl._create_unverified_context()
UA = 'RetroRadio-iOS6/1.0'

BAD_EXT = ('.ogg', '.opus', '.flac', '.wav', '.wma', '.asf', '.mp4', '.mkv', '.avi', '.pdf', '.png', '.jpg')
BAD_SCHEME = ('rtmp', 'mms', 'file', 'ftp', 'udp')


def supported(url):
    if not url or not url.startswith(('http://', 'https://')):
        return False
    if '[' in url:  # IPv6 literal (iOS 4s Wi-Fi / relay IPv4 only)
        return False
    low = url.lower().split('?')[0]
    if low.endswith(BAD_EXT):
        return False
    return True


def m3u_entries(path, default_province='其他'):
    out = []
    if not os.path.isfile(path):
        return out
    with open(path, encoding='utf-8', errors='replace') as f:
        lines = [l.strip() for l in f]
    pending = {}
    for line in lines:
        if not line:
            continue
        if line.startswith('#EXTINF:'):
            pending = {}
            m = re.search(r'tvg-name="([^"]*)"', line)
            m2 = re.search(r'group-title="([^"]*)"', line)
            m3 = re.search(r'tvg-logo="([^"]*)"', line)
            comma = line.rfind(',')
            name = line[comma + 1:].strip() if comma > 0 else ''
            pending['name'] = name or (m.group(1) if m else '')
            pending['category'] = m2.group(1) if m2 else ''
            pending['favicon'] = m3.group(1) if m3 else ''
            continue
        if line.startswith('#'):
            continue
        url = line.split()[0]
        if supported(url):
            rec = {
                'name': pending.get('name') or url,
                'province': default_province,
                'category': pending.get('category') or '综合',
                'url': url,
                'favicon': pending.get('favicon', ''),
                'type': 'hls' if '.m3u8' in url.lower() else 'mp3',
                'alts': [],
                'source': os.path.basename(path),
            }
            out.append(rec)
        pending = {}
    return out


def radio_browser_entries():
    out = []
    for cc in ('CN', 'TW', 'HK', 'MO'):
        url = ('https://de1.api.radio-browser.info/json/stations/search?'
               'countrycode=%s&hidebroken=true&order=clickcount&reverse=true&limit=80' % cc)
        try:
            req = urllib.request.Request(url, headers={'User-Agent': UA})
            with urllib.request.urlopen(req, timeout=12, context=CTX) as r:
                arr = json.loads(r.read().decode('utf-8'))
        except Exception as e:
            print('  radio-browser %s failed: %s' % (cc, e), file=sys.stderr)
            continue
        for x in arr:
            u = x.get('url_resolved') or x.get('url') or ''
            if not supported(u):
                continue
            codec = (x.get('codec') or '').upper()
            hls = bool(x.get('hls')) or '.m3u8' in u.lower()
            if codec and not any(k in codec for k in ('MP3', 'AAC', 'UNKNOWN')) and not hls:
                continue
            province = {'CN': '其他', 'TW': '中国台湾', 'HK': '中国香港', 'MO': '中国澳门'}[cc]
            out.append({
                'name': (x.get('name') or u).strip(),
                'province': province,
                'category': '综合',
                'url': u,
                'favicon': x.get('favicon') or '',
                'type': 'hls' if hls else ('aac' if 'AAC' in codec else 'mp3'),
                'alts': [],
                'source': 'radio-browser',
                'votes': int(x.get('votes') or 0),
                'clicks': int(x.get('clickcount') or 0),
            })
    return out


def china_radio_entries():
    path = os.path.join(SRC, 'china_radio.json')
    if not os.path.isfile(path):
        return []
    d = json.load(open(path, encoding='utf-8'))
    out = []
    for x in d.get('stations', []):
        u = x.get('u') or ''
        if not supported(u):
            continue
        alts = [a for a in (x.get('alt') or []) if supported(a)][:3]
        out.append({
            'name': (x.get('n') or u).strip(),
            'province': x.get('p') or '其他',
            'category': x.get('c') or '综合',
            'url': u,
            'favicon': '',
            'type': x.get('t') or ('hls' if '.m3u8' in u.lower() else 'mp3'),
            'alts': alts,
            'source': 'china-radio',
            'upstream_ok': bool(x.get('ok')),
        })
    return out


def probe(rec):
    url = rec['url']
    req = urllib.request.Request(url, headers={
        'User-Agent': UA, 'Icy-MetaData': '1', 'Accept': '*/*'
    })
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT, context=CTX) as r:
            status = r.getcode()
            ct = (r.headers.get('Content-Type') or '').lower()
            meta = r.headers.get('icy-metaint') or ''
            chunk = r.read(2048)
        if status != 200 or len(chunk) < 32:
            return None
        head = chunk[:256].lstrip()
        if head.startswith(b'#EXTM3U'):
            rec['type'] = 'hls'
        elif 'mpegurl' in ct or '.m3u8' in url.lower():
            rec['type'] = 'hls'
        elif 'ogg' in ct or 'flac' in ct or chunk[:4] == b'OggS':
            return None
        rec['contentType'] = ct
        rec['metaint'] = int(meta) if meta.isdigit() else 0
        rec['alive'] = True
        return rec
    except Exception:
        return None


def dedupe(recs):
    seen = {}
    out = []
    for r in recs:
        key = re.sub(r'[^a-z0-9]', '', r['url'].lower().rstrip('/'))
        if key in seen:
            # merge alternates on duplicate
            for a in r.get('alts', []):
                if a not in seen[key].setdefault('alts', []):
                    seen[key]['alts'].append(a)
            continue
        seen[key] = r
        out.append(r)
    return out


def norm_cat(cat):
    if not cat:
        return '综合'
    c = cat.strip()
    for k in ('新闻', '音乐', '交通', '文艺', '经济', '生活', '综合', '体育', '农村', '外语', '民族'):
        if k in c:
            return k
    return '综合'


def to_station(rec, idx):
    name = rec['name'].strip() or '未命名电台'
    url = rec['url']
    hls = (rec.get('type') == 'hls') or ('.m3u8' in url.lower())
    codec = 'HLS' if hls else ('AAC' if (rec.get('type') == 'aac' or 'aac' in (rec.get('contentType') or '')) else 'MP3')
    tags = [norm_cat(rec.get('category'))]
    if rec.get('province') and rec['province'] != '其他':
        tags.append(rec['province'])
    return {
        'stationUUID': 'cn-%04d-%s' % (idx, re.sub(r'[^a-z0-9]', '', url.lower())[:16]),
        'name': name,
        'streamURL': url,
        'faviconURL': rec.get('favicon') or '',
        'country': '中国',
        'countryCode': 'CN',
        'language': 'chinese',
        'codec': codec,
        'bitrate': 128 if codec != 'HLS' else 64,
        'tags': ','.join(tags),
        'province': rec.get('province') or '其他',
        'category': norm_cat(rec.get('category')),
        'hls': hls,
        'lastCheckOK': True,
        'isSeed': True,
        'altURLs': rec.get('alts') or [],
        'source': rec.get('source') or '',
    }


def main():
    print('=== Collecting upstream sources ===')
    recs = []
    cr = china_radio_entries()
    fm = m3u_entries(os.path.join(SRC, 'fm_mingming.m3u'), '其他')
    cm = m3u_entries(os.path.join(SRC, 'china_mixer.m3u'), '其他')
    rb = radio_browser_entries()
    print('  china-radio=%d fm.m3u=%d China.m3u=%d radio-browser=%d' % (len(cr), len(fm), len(cm), len(rb)))
    # Priority: radio-browser (fresh) > china-radio (with ok flag) > fm.m3u > China.m3u
    recs = dedupe(rb + cr + fm + cm)
    # Prefer upstream-checked alive or radio-browser
    candidates = [r for r in recs if r.get('source') == 'radio-browser' or r.get('upstream_ok') or r.get('source') != 'china-radio']
    print('  probing %d candidate streams with 40 workers...' % len(candidates))
    alive = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=40) as ex:
        for res in ex.map(probe, candidates):
            if res:
                alive.append(res)
    print('  alive=%d / %d' % (len(alive), len(candidates)))
    # Probe alternates for top candidates (cheap subset)
    alt_targets = [r for r in alive if r.get('alts')][:60]
    def probe_alt(pair):
        return probe({'url': pair[1], 'name': '', 'province': '其他', 'category': '综合', 'type': 'mp3', 'alts': [], 'source': 'alt'})
    alt_pairs = [(r, a) for r in alt_targets for a in r['alts']]
    with concurrent.futures.ThreadPoolExecutor(max_workers=30) as ex:
        for res in ex.map(probe_alt, alt_pairs):
            pass

    # Infer province/category from station name when upstream left it generic
    PROVINCES = ['中央', '北京', '上海', '天津', '重庆', '河北', '山西', '内蒙古', '辽宁', '吉林',
                 '黑龙江', '江苏', '浙江', '安徽', '福建', '江西', '山东', '河南', '湖北', '湖南',
                 '广东', '广西', '海南', '四川', '贵州', '云南', '西藏', '陕西', '甘肃', '青海',
                 '宁夏', '新疆', '中国香港', '中国澳门', '中国台湾']
    CAT_WORDS = [('音乐', '音乐'), ('新闻', '新闻'), ('交通', '交通'), ('财经', '经济'),
                 ('经济', '经济'), ('文艺', '文艺'), ('故事', '文艺'), ('体育', '体育'),
                 ('生活', '生活'), ('旅游', '生活'), ('乡村', '农村'), ('农民', '农村'),
                 ('蒙语', '民族'), ('藏语', '民族'), ('维吾尔', '民族')]
    for r in alive:
        nm = r['name']
        if not r.get('province') or r.get('province') == '其他':
            for p in PROVINCES:
                if p in nm or (p == '中央' and any(k in nm for k in ('CNR', 'CRI', 'CGTN'))):
                    r['province'] = p
                    break
        inferred = None
        for k, c in CAT_WORDS:
            if k in nm:
                inferred = c
                break
        r['category'] = inferred or norm_cat(r.get('category'))

    def name_key(s):
        s = re.sub(r'(FM|AM)\s*\d+(\.\d+)?', '', s.upper())
        return re.sub(r'[\s\-_·()（）\[\]【】,，。:：/]+', '', s)

    # Must-have national / marquee Chinese stations
    MUST = ['CNR-1', 'CNR-3 音乐之声', 'CNR 中国之声', '中国之声', '经济之声', '音乐之声',
            'CRI', 'RTHK radio 1', 'RTHK radio 2', '北京音乐广播', '北京交通广播',
            '上海动感101', '上海交通广播', '广东音乐之声', '浙江音乐', '江苏音乐',
            '四川音乐', '山东音乐', 'Hit FM', 'MusicRadio', '中国国际广播电台', '凤凰']

    def score(r):
        s = 0
        if r.get('source') == 'radio-browser':
            s += 50 + min(r.get('clicks', 0) / 100, 30)
        if r.get('source') == 'china-radio':
            s += 40
        if r.get('type') == 'hls':
            s += 8
        if r.get('metaint'):
            s += 6
        return s
    alive.sort(key=score, reverse=True)

    seeds = []
    seen_name = set()
    seen_keys = set()
    by_prov = {}
    by_cat = {}
    def take(r):
        nk = name_key(r['name'])
        if nk in seen_keys or len(nk) < 2:
            return False
        seen_keys.add(nk)
        seen_name.add(r['name'])
        p = r.get('province') or '其他'
        c = norm_cat(r.get('category'))
        by_prov[p] = by_prov.get(p, 0) + 1
        by_cat[c] = by_cat.get(c, 0) + 1
        seeds.append(r)
        return True

    # 1) marquee stations first (max 20)
    for kw in MUST:
        if sum(1 for s in seeds if any(k in s['name'] for k in MUST)) >= 24:
            break
        for r in alive:
            if kw.lower() in r['name'].lower() and name_key(r['name']) not in seen_keys:
                if take(r):
                    break
    # 2) round-robin by province to guarantee nationwide coverage
    buckets = {}
    for r in alive:
        buckets.setdefault(r.get('province') or '其他', []).append(r)
    CAT_PRIO = {'音乐': 0, '经济': 1, '文艺': 2, '新闻': 3, '生活': 4, '综合': 5, '交通': 6, '其他': 7}
    for k in buckets:
        buckets[k].sort(key=lambda r: CAT_PRIO.get(norm_cat(r.get('category')), 9))
    keys = sorted(buckets.keys(), key=lambda k: -len(buckets[k]))
    pos = {k: 0 for k in keys}
    while len(seeds) < 84:
        added = 0
        for k in keys:
            if len(seeds) >= 84:
                break
            cap = 8 if k in ('中央', '其他', '中国香港', '中国澳门', '中国台湾') else 4
            if by_prov.get(k, 0) >= cap:
                continue
            arr = buckets[k]
            tries = 0
            while pos[k] < len(arr) and tries < 60 and len(seeds) < 84:
                r = arr[pos[k]]
                pos[k] += 1
                tries += 1
                c = norm_cat(r.get('category'))
                cat_cap = {'音乐': 40, '新闻': 18, '综合': 18, '交通': 12}.get(c, 8)
                if by_cat.get(c, 0) >= cat_cap:
                    continue
                if take(r):
                    added += 1
                    break
        if added == 0:
            break
    # 3) fill remaining with music / news from any province
    for prefer in ('音乐', '新闻', '交通', '经济', '文艺'):
        for r in alive:
            if len(seeds) >= 84:
                break
            if norm_cat(r.get('category')) == prefer and take(r):
                pass

    # Preserve existing 12 verified seeds (including international) and append Chinese
    seed_path = os.path.join(RES, 'seed_stations.json')
    base = [x for x in json.load(open(seed_path, encoding='utf-8')) if not str(x.get('stationUUID', '')).startswith('cn-')]
    out_seeds = list(base)
    for i, r in enumerate(seeds):
        out_seeds.append(to_station(r, i + len(base)))
    with open(seed_path, 'w', encoding='utf-8') as f:
        json.dump(out_seeds, f, ensure_ascii=False, indent=2)
        f.write('\n')

    # Full Chinese catalog (up to 400 alive, compact)
    cat_path = os.path.join(RES, 'chinese_catalog.json')
    catalog = [to_station(r, i) for i, r in enumerate(alive[:400])]
    with open(cat_path, 'w', encoding='utf-8') as f:
        json.dump(catalog, f, ensure_ascii=False, separators=(',', ':'))
        f.write('\n')

    print('  seed_stations.json: %d stations (%d CN added), %d bytes' % (
        len(out_seeds), len(seeds), os.path.getsize(seed_path)))
    print('  chinese_catalog.json: %d stations, %d bytes' % (len(catalog), os.path.getsize(cat_path)))
    print('  provinces=%d categories=%s' % (len(by_prov), json.dumps(by_cat, ensure_ascii=False)))


if __name__ == '__main__':
    main()