#!/usr/bin/env python3
"""Enrich faviconURL in RetroRadio station datasets via Radio Browser + DDG icon proxy."""
import concurrent.futures, json, os, re, ssl, sys, urllib.parse, urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
RES = os.path.join(ROOT, 'Resources')
UA = 'RetroRadio-iOS6/1.0'
CTX = ssl._create_unverified_context()
TYPES = ('image/png', 'image/jpeg', 'image/jpg', 'image/x-icon', 'image/vnd.microsoft.icon', 'image/ico', 'image/gif')

def http_get(url, timeout=6):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept': 'image/*,*/*;q=0.8'})
    with urllib.request.urlopen(req, timeout=timeout, context=CTX) as r:
        return r.getcode(), (r.headers.get('Content-Type') or '').lower(), r.read(262144)

def norm_url(u):
    u = (u or '').strip().lower()
    u = re.sub(r'^https?://', '', u)
    u = re.sub(r'^www\.', '', u)
    return u.rstrip('/')

def norm_name(n):
    n = (n or '').lower()
    n = re.sub(r'(fm|am)\s*\d+(\.\d+)?', '', n)
    return re.sub(r'[\s\-_·()（）\[\]【】,，。:：/]+', '', n)

def favicon_ok(url):
    if not url or not url.startswith(('http://', 'https://')):
        return False
    low = url.lower().split('?')[0]
    if low.endswith(('.svg', '.webp', '.gif')):
        return False
    return True

def probe(url):
    try:
        code, ct, data = http_get(url, 6)
        if code != 200 or len(data) < 80:
            return None
        if data[:4] == b'\x89PNG' or data[:3] == b'\xff\xd8\xff' or data[:4] == b'\x00\x00\x01\x00' or data[:4] == b'\x00\x00\x02\x00':
            return url
        if 'image' in ct and not ('svg' in ct or 'webp' in ct):
            return url
    except Exception:
        pass
    return None

def load_rb_country(cc):
    out = []
    for offset in (0, 1000):
        url = ('https://de1.api.radio-browser.info/json/stations/search?countrycode=%s&hidebroken=true'
               '&order=clickcount&reverse=true&limit=1000&offset=%d' % (cc, offset))
        try:
            req = urllib.request.Request(url, headers={'User-Agent': UA})
            with urllib.request.urlopen(req, timeout=20, context=CTX) as r:
                arr = json.loads(r.read().decode('utf-8'))
        except Exception as e:
            print('  rb %s offset %d failed: %s' % (cc, offset, e), file=sys.stderr)
            break
        if not arr:
            break
        out.extend(arr)
        if len(arr) < 1000:
            break
    return out

def search_rb_name(name):
    try:
        q = urllib.parse.quote(name[:24])
        url = 'https://de1.api.radio-browser.info/json/stations/search?name=%s&limit=5' % q
        req = urllib.request.Request(url, headers={'User-Agent': UA})
        with urllib.request.urlopen(req, timeout=8, context=CTX) as r:
            return json.loads(r.read().decode('utf-8'))
    except Exception:
        return []

def main():
    print('=== Fetching Radio Browser country catalogs ===')
    rb = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
        for arr in ex.map(load_rb_country, ('CN', 'TW', 'HK', 'MO')):
            rb.extend(arr)
    print('  radio-browser rows:', len(rb))
    by_url, by_name = {}, {}
    for x in rb:
        fav = (x.get('favicon') or '').strip()
        home = (x.get('homepage') or '').strip()
        for u in (x.get('url_resolved'), x.get('url')):
            if u:
                by_url.setdefault(norm_url(u), (fav, home))
        nm = norm_name(x.get('name'))
        if nm and favicon_ok(fav):
            by_name.setdefault(nm, (fav, home))

    def enrich_file(fn, pretty):
        path = os.path.join(RES, fn)
        data = json.load(open(path, encoding='utf-8'))
        # first pass from maps
        todo = []
        for s in data:
            cur = (s.get('faviconURL') or '').strip()
            if favicon_ok(cur) and cur:
                continue
            match = by_url.get(norm_url(s.get('streamURL'))) or by_name.get(norm_name(s.get('name')))
            if match and favicon_ok(match[0]):
                s['faviconURL'] = match[0]
                todo.append((s, match[0]))
            elif match and match[1]:
                s['_homepage'] = match[1]
        # second pass: RB name search for remaining
        missing = [s for s in data if not favicon_ok((s.get('faviconURL') or '').strip())]
        print('  %s: %d empty after map, searching by name...' % (fn, len(missing)))
        def lookup(s):
            arr = search_rb_name(s.get('name') or '')
            nn = norm_name(s.get('name'))
            best = None
            for x in arr:
                if norm_name(x.get('name')) == nn or (len(nn) >= 4 and nn in norm_name(x.get('name'))):
                    best = x
                    break
            if not best and arr:
                best = arr[0]
            return s, best
        with concurrent.futures.ThreadPoolExecutor(max_workers=16) as ex:
            for s, best in ex.map(lookup, missing):
                if best:
                    fav = (best.get('favicon') or '').strip()
                    home = (best.get('homepage') or '').strip()
                    if favicon_ok(fav):
                        s['faviconURL'] = fav
                        if home: s['_homepage'] = home
                    elif home:
                        s['_homepage'] = home
        # third pass: DDG icon proxy for entries with homepage
        cands = []
        for s in data:
            cur = (s.get('faviconURL') or '').strip()
            if favicon_ok(cur) and cur:
                cands.append((s, cur))
            elif s.get('_homepage'):
                host = urllib.parse.urlparse(s['_homepage']).hostname or ''
                host = host.lower().lstrip('.')
                if host.startswith('www.'):
                    host = host[4:]
                if host and '.' in host and not re.match(r'^\d+\.\d+', host):
                    cands.append((s, 'https://icons.duckduckgo.com/ip3/%s.ico' % host))
        print('  %s: probing %d favicon candidates...' % (fn, len(cands)))
        def check(pair):
            s, url = pair
            return s, url, probe(url)
        ok_count = 0
        with concurrent.futures.ThreadPoolExecutor(max_workers=28) as ex:
            for s, url, ok in ex.map(check, cands):
                if ok:
                    s['faviconURL'] = url
                    ok_count += 1
                elif s.get('faviconURL') == url:
                    s['faviconURL'] = ''
        for s in data:
            s.pop('_homepage', None)
        with open(path, 'w', encoding='utf-8') as f:
            if pretty:
                json.dump(data, f, ensure_ascii=False, indent=2)
            else:
                json.dump(data, f, ensure_ascii=False, separators=(',', ':'))
            f.write('\n')
        n = len(data); has = sum(1 for x in data if (x.get('faviconURL') or '').strip())
        print('  %s: favicon coverage %d/%d (%.0f%%)' % (fn, has, n, 100.0 * has / n))

    enrich_file('seed_stations.json', True)
    enrich_file('chinese_catalog.json', False)

if __name__ == '__main__':
    main()