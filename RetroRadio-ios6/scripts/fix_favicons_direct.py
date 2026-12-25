#!/usr/bin/env python3
"""Replace DDG icon-proxy URLs with direct station favicons (device-friendly static TLS)."""
import concurrent.futures, json, os, re, ssl, urllib.parse, urllib.request

RES = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', 'Resources'))
UA = ('Mozilla/5.0 (iPhone; CPU iPhone OS 6_1_3 like Mac OS X) AppleWebKit/536.26 '
      '(KHTML, like Gecko) Version/6.0 Mobile/10B329 Safari/8536.25 RetroRadio/1.0')
CTX = ssl._create_unverified_context()

DIRECT = {
    '101 Smooth Jazz': 'http://101smoothjazz.com/favicon.ico',
    'NPR 24H News': 'https://www.npr.org/favicon.ico',
    'Radio Paradise Main Mix': 'https://radioparadise.com/apple-touch-icon.png',
    'Radio 24 Italy': 'https://www.radio24.it/favicon.ico',
    'CCTV-13 新闻伴音': 'https://www.cctv.com/favicon.ico',
    'CCTV-13 新闻（伴音）': 'https://www.cctv.com/favicon.ico',
    '怀旧音乐广播': 'https://www.ximalaya.com/favicon.ico',
    'CNR-1 中国之声': 'https://cnvod.cnr.cn/audio2017/ondemand/media/1100/20210425/1619317448858.jpg',
}

def probe(url):
    try:
        req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept': 'image/*,*/*;q=0.8'})
        with urllib.request.urlopen(req, timeout=7, context=CTX) as r:
            if r.getcode() != 200:
                return None
            data = r.read(262144)
            ct = (r.headers.get('Content-Type') or '').lower()
            if len(data) < 80:
                return None
            if data[:4] == b'\x89PNG' or data[:3] == b'\xff\xd8\xff' or data[:4] == b'\x00\x00\x01\x00':
                return url
            if 'image' in ct and 'svg' not in ct and 'webp' not in ct and 'html' not in ct:
                return url
    except Exception:
        return None
    return None

def main():
    for fn, pretty in (('seed_stations.json', True), ('chinese_catalog.json', False)):
        p = os.path.join(RES, fn)
        data = json.load(open(p, encoding='utf-8'))
        jobs = []
        for s in data:
            name = s.get('name') or ''
            if name in DIRECT:
                s['faviconURL'] = DIRECT[name]
            fav = (s.get('faviconURL') or '').strip()
            if 'icons.duckduckgo.com' in fav:
                m = re.search(r'icons\.duckduckgo\.com/ip3/([^/]+)\.ico', fav)
                if m:
                    dom = m.group(1)
                    cands = ['https://%s/favicon.ico' % dom, 'https://%s/apple-touch-icon.png' % dom,
                             'https://www.%s/favicon.ico' % dom]
                    jobs.append((s, cands))
        def check(job):
            s, cands = job
            for c in cands:
                ok = probe(c)
                if ok:
                    return s, ok
            return s, ''
        with concurrent.futures.ThreadPoolExecutor(max_workers=24) as ex:
            for s, ok in ex.map(check, jobs):
                s['faviconURL'] = ok
        with open(p, 'w', encoding='utf-8') as f:
            if pretty: json.dump(data, f, ensure_ascii=False, indent=2)
            else: json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
            f.write('\n')
        n = len(data); has = sum(1 for x in data if (x.get('faviconURL') or '').strip())
        ddg = sum(1 for x in data if 'duckduckgo' in (x.get('faviconURL') or ''))
        print('%s: direct favicon coverage %d/%d, remaining ddg=%d' % (fn, has, n, ddg))

if __name__ == '__main__':
    main()