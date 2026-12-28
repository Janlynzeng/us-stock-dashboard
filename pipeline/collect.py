#!/usr/bin/env python3
"""美股新手看板 · 每日数据采集（只用标准库，0 API key）

产出 data/latest.json（并复制到 site/data.json），供 Flutter App / 网页版读取。
源：
  腾讯自选股 qt.gtimg.cn        指数 / VIX / 个股（价、涨跌、52周、PE、市值）+ 日线算均线
  CNBC quote webservice        黄金 / WTI / 美元指数 / BTC
  美国财政部 CMT CSV            2Y / 10Y 美债收益率（官方日频）
  alternative.me               加密恐惧贪婪指数
  FRED DFF / PCEPILFE          联邦基金有效利率 / 核心 PCE 同比
  futunn.com 综合热度榜          5 只最热美股（服务端渲染，免登录）
  CNBC RSS + 新浪财经 roll      新闻标题（给 AI 点评做素材）
"""
import json
import os
import re
import sys
import time
import datetime as dt
import urllib.request
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA_DIR = os.path.join(ROOT, "data")
SITE_DIR = os.path.join(ROOT, "site")
UA = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/131.0 Safari/537.36")
NOW = dt.datetime.now(dt.timezone(dt.timedelta(hours=8)))


def fetch(url, headers=None, timeout=15, retries=2, encoding=None):
    h = {"User-Agent": UA, "Accept": "*/*"}
    if headers:
        h.update(headers)
    last = None
    for attempt in range(retries + 1):
        try:
            req = urllib.request.Request(url, headers=h)
            with urllib.request.urlopen(req, timeout=timeout) as r:
                raw = r.read()
            return raw.decode(encoding) if encoding else raw.decode("utf-8", "ignore")
        except Exception as e:  # noqa
            last = e
            time.sleep(0.8)
    print(f"  ! fetch failed {url[:90]} -> {last}", file=sys.stderr)
    return None


def num(v, default=None):
    try:
        if v is None or v == "":
            return default
        return float(str(v).replace(",", "").replace("%", "").replace("+", ""))
    except Exception:
        return default


# ---------------- 腾讯行情 ----------------
def tencent_quotes(symbols):
    """symbols: ['usNVDA', 'usINX', ...] -> {symbol: dict}"""
    out = {}
    for i in range(0, len(symbols), 30):
        chunk = symbols[i:i + 30]
        txt = fetch("https://qt.gtimg.cn/q=" + ",".join(chunk), encoding="gbk", timeout=12)
        if not txt:
            continue
        for line in txt.split(";"):
            line = line.strip()
            if not line.startswith("v_"):
                continue
            key, _, payload = line.partition("=")
            key = key[2:].strip()
            f = payload.strip().strip('"').split("~")
            if len(f) < 50 or not f[3]:
                continue
            out[key] = {
                "name": f[1],
                "fullCode": f[2],
                "price": num(f[3]),
                "prev": num(f[4]),
                "open": num(f[5]),
                "time": f[30],
                "chg": num(f[31]),
                "chgPct": num(f[32]),
                "high": num(f[33]),
                "low": num(f[34]),
                "volume": num(f[36]),
                "pe": num(f[41]),
                "mktCap": num(f[45]),
                "enName": f[46],
                "hi52": num(f[48]),
                "lo52": num(f[49]),
            }
    return out


def tencent_daily(full_code, days=70):
    """日线收盘序列（含当日）"""
    url = ("https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param="
           + urllib.parse.quote(f"us{full_code},day,,,{days},qfq"))
    txt = fetch(url, timeout=12)
    if not txt:
        return []
    try:
        d = json.loads(txt)["data"]["us" + full_code]
        rows = d.get("qfqday") or d.get("day") or []
        return [{"date": r[0], "open": num(r[1]), "close": num(r[2]),
                 "high": num(r[3]), "low": num(r[4]), "volume": num(r[5])} for r in rows]
    except Exception:
        return []


def ma(vals, n):
    if len(vals) < n:
        return None
    return round(sum(vals[-n:]) / n, 2)


# ---------------- CNBC ----------------
def cnbc_quotes(symbols):
    s = "|".join(urllib.parse.quote(x, safe="") for x in symbols)
    url = ("https://quote.cnbc.com/quote-html-webservice/restQuote/symbolType/symbol"
           f"?symbols={s}&requestMethod=itv&noform=1&partnerId=2&fund=1&exthrs=1&output=json&events=1")
    txt = fetch(url, timeout=15)
    out = {}
    if not txt:
        return out
    try:
        for q in json.loads(txt)["FormattedQuoteResult"]["FormattedQuote"]:
            out[q.get("symbol")] = {
                "name": q.get("name") or q.get("altName"),
                "price": num(q.get("last")),
                "chg": num(q.get("change")),
                "chgPct": num(q.get("change_pct")),
                "prev": num(q.get("previous_day_closing")),
                "time": q.get("last_time"),
            }
    except Exception as e:
        print("  ! cnbc parse", e, file=sys.stderr)
    return out


# ---------------- 财政部 ----------------
def treasury_curve():
    year = NOW.year
    url = ("https://home.treasury.gov/resource-center/data-chart-center/interest-rates/"
           f"daily-treasury-rates.csv/{year}/all?type=daily_treasury_yield_curve"
           f"&field_tdr_date_value={year}&page&_format=csv")
    txt = fetch(url, timeout=20)
    rows = []
    if txt:
        lines = [l for l in txt.strip().splitlines() if l.strip()]
        if len(lines) > 2:
            cols = [c.strip('"') for c in lines[0].split(",")]
            i2, i10 = cols.index("2 Yr"), cols.index("10 Yr")
            for l in lines[1:6]:
                p = l.split(",")
                rows.append({"date": p[0], "y2": num(p[i2]), "y10": num(p[i10])})
    # CSV 第一行是最新日期
    if not rows:
        return None
    cur, prev = rows[0], rows[1] if len(rows) > 1 else rows[0]
    return {
        "date": cur["date"],
        "y2": cur["y2"], "y10": cur["y10"],
        "y2Chg": round(cur["y2"] - prev["y2"], 2),
        "y10Chg": round(cur["y10"] - prev["y10"], 2),
    }


# ---------------- 恐惧贪婪 / FRED ----------------
def crypto_fng():
    txt = fetch("https://api.alternative.me/fng/?limit=2", timeout=12)
    if not txt:
        return None
    try:
        data = json.loads(txt)["data"]
        cur = data[0]
        prev = data[1] if len(data) > 1 else None
        return {
            "value": int(cur["value"]),
            "label": cur["value_classification"],
            "prev": int(prev["value"]) if prev else None,
        }
    except Exception:
        return None


def fred_series(series_id, cosd=None):
    """FRED 对 python-urllib 连接很慢（常见 60s 超时），curl 只要几秒 -> 走 curl"""
    import subprocess
    url = f"https://fred.stlouisfed.org/graph/fredgraph.csv?id={series_id}"
    if cosd:
        url += f"&cosd={cosd}"
    txt = None
    try:
        # FRED 从香港访问不稳定（HTTP/2 断流、25s 无响应），只给 8 秒，失败就用 config 兜底
        txt = subprocess.run(["curl", "-sS", "-m", "8", "-A", UA, url],
                             capture_output=True, text=True, timeout=12).stdout
    except Exception:
        txt = None
    if not txt or len(txt) < 20:
        txt = None
    if not txt:
        return []
    rows = []
    for l in txt.strip().splitlines()[1:]:
        p = l.split(",")
        if len(p) >= 2 and p[1] not in (".", ""):
            rows.append((p[0], num(p[1])))
    return rows


def fred_macro():
    out = {}
    dff = fred_series("DFF", cosd=(NOW - dt.timedelta(days=20)).strftime("%Y-%m-%d"))
    if dff:
        out["effr"] = {"date": dff[-1][0], "value": dff[-1][1]}
    pce = fred_series("PCEPILFE", cosd=(NOW - dt.timedelta(days=800)).strftime("%Y-%m-%d"))
    if len(pce) >= 13:
        cur, year_ago = pce[-1], pce[-13]
        out["corePce"] = {
            "month": cur[0][:7],
            "yoy": round((cur[1] / year_ago[1] - 1) * 100, 1),
            "prevYoy": round((pce[-2][1] / pce[-14][1] - 1) * 100, 1) if len(pce) >= 14 else None,
        }
    return out


# ---------------- 富途热度榜 ----------------
def futu_heat(blocklist):
    txt = fetch("https://www.futunn.com/quote/us/most-active-stocks", timeout=20)
    if not txt:
        return [], None
    i = txt.find('"heat_list":{"list":[')
    if i < 0:
        return [], None
    j = txt.index("[", i)
    depth, k = 0, j
    while k < len(txt):
        if txt[k] == "[":
            depth += 1
        elif txt[k] == "]":
            depth -= 1
            if depth == 0:
                break
        k += 1
    try:
        lst = json.loads(txt[j:k + 1])
    except Exception as e:
        print("  ! futu parse", e, file=sys.stderr)
        return [], None
    out = []
    for it in lst:
        code = (it.get("stockCode") or "").upper()
        if not code or code in blocklist:
            continue
        out.append({
            "rank": len(out) + 1,
            "code": code,
            "name": it.get("name"),
            "price": num(it.get("price")),
            "chgPct": num(it.get("changeRatio")),
            "heat": num(it.get("averageIndex")),
            "heatPrev": num(it.get("averageComparedWithPre")),
            "tradeIndex": num(it.get("tradeIndex")),
            "searchIndex": num(it.get("searchIndex")),
            "newsIndex": num(it.get("newsIndex")),
            "newsTitle": (it.get("newsInfo") or {}).get("title"),
        })
        if len(out) >= 5:
            break
    return out, NOW.isoformat(timespec="seconds")


# ---------------- 新闻 ----------------
def cnbc_rss(url):
    txt = fetch(url, timeout=15)
    items = []
    if not txt:
        return items
    for m in re.finditer(r"<item>(.*?)</item>", txt, re.S):
        blk = m.group(1)
        t = re.search(r"<title>(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?</title>", blk, re.S)
        l = re.search(r"<link>(.*?)</link>", blk, re.S)
        d = re.search(r"<pubDate>(.*?)</pubDate>", blk, re.S)
        if t:
            items.append({"title": clean(t.group(1)), "url": l.group(1).strip() if l else None,
                          "ts": d.group(1).strip() if d else None})
    return items


def sina_news(limit=20):
    url = ("https://feed.mix.sina.com.cn/api/roll/get?pageid=153&lid=2516"
           f"&num={limit}&page=1")
    txt = fetch(url, headers={"Referer": "https://finance.sina.com.cn/"}, timeout=15)
    if not txt:
        return []
    try:
        rows = json.loads(txt).get("result", {}).get("data", []) or []
        return [{"title": clean(r.get("title", "")), "url": r.get("url"),
                 "ts": int(r["ctime"]) if r.get("ctime") else None} for r in rows]
    except Exception:
        return []


def clean(s):
    s = re.sub(r"<[^>]+>", "", s or "")
    s = (s.replace("&amp;", "&").replace("&quot;", '"').replace("&#39;", "'")
          .replace("&lt;", "<").replace("&gt;", ">").replace("&nbsp;", " "))
    return re.sub(r"\s+", " ", s).strip()


# ---------------- 主流程 ----------------
WEEKDAY_ZH = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]


def main():
    cfg = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "config.json")))
    watch = [c.upper() for c in cfg.get("watchlist", [])]

    print("· 腾讯行情: 指数 / VIX / 自选股")
    idx_syms = ["usINX", "usIXIC", "usDJI", "usVIX"]
    q_idx = tencent_quotes(idx_syms)
    q_stk = tencent_quotes(["us" + c for c in watch])

    indices = []
    for sym, name, en in [("usINX", "标普500", "S&P 500"), ("usIXIC", "纳斯达克", "NASDAQ"),
                          ("usDJI", "道琼斯", "Dow Jones")]:
        q = q_idx.get(sym)
        if not q:
            continue
        indices.append({"id": sym.replace("us", ""), "name": name, "en": en,
                        "value": q["price"], "prev": q["prev"], "chg": q["chg"],
                        "chgPct": q["chgPct"], "high": q["high"], "low": q["low"]})

    # 腾讯的 usVIX 是冻结值（时间戳停在 12/07），VIX 改从 CNBC 取
    vix_c = cnbc_quotes([".VIX"]).get(".VIX") or {}
    vix_prev = (vix_c.get("price") - vix_c.get("chg")) if vix_c.get("price") is not None and vix_c.get("chg") is not None else None
    vix = {"value": vix_c.get("price"),
           "chg": vix_c.get("chg"),
           "chgPct": vix_c.get("chgPct") if vix_c.get("chgPct") is not None else 0.0,
           "prev": vix_prev}

    # 交易日（取第一个指数的时间戳）
    market_date = None
    mt = (q_idx.get("usINX") or {}).get("time") or ""
    if mt[:10].count("-") == 2:
        market_date = mt[:10]

    print("· 腾讯日线: 均线 / 52 周位置 / 量能")
    watchlist = []
    for code in watch:
        q = q_stk.get("us" + code)
        if not q:
            watchlist.append({"code": code, "error": "quote unavailable"})
            continue
        daily = tencent_daily(q["fullCode"], 70)
        closes = [d["close"] for d in daily if d["close"]]
        vols = [d["volume"] for d in daily if d["volume"]]
        item = {
            "code": code, "name": q["name"], "enName": q["enName"],
            "price": q["price"], "prev": q["prev"], "chg": q["chg"], "chgPct": q["chgPct"],
            "hi52": q["hi52"], "lo52": q["lo52"], "pe": q["pe"], "mktCap": q["mktCap"],
            "ma5": ma(closes, 5), "ma20": ma(closes, 20), "ma60": ma(closes, 60),
            "vol": q["volume"],
            "volAvg5": round(sum(vols[-6:-1]) / 5) if len(vols) >= 6 else None,
            "pos52": round((q["price"] - q["lo52"]) / (q["hi52"] - q["lo52"]) * 100, 1)
            if q["hi52"] and q["lo52"] and q["hi52"] > q["lo52"] else None,
            "bars": len(closes),
        }
        watchlist.append(item)

    print("· 腾讯行情: 11 个板块 ETF")
    SECTORS = [("XLK", "信息技术"), ("XLC", "通信服务"), ("XLY", "可选消费"), ("XLP", "必需消费"),
               ("XLE", "能源"), ("XLF", "金融"), ("XLV", "医疗保健"), ("XLI", "工业"),
               ("XLB", "原材料"), ("XLRE", "房地产"), ("XLU", "公用事业")]
    q_sec = tencent_quotes(["us" + c for c, _ in SECTORS])
    sectors = []
    for code, cname in SECTORS:
        q = q_sec.get("us" + code)
        if not q or q.get("chgPct") is None:
            continue
        sectors.append({"code": code, "name": cname, "price": q["price"], "chgPct": q["chgPct"]})
    sectors.sort(key=lambda x: x["chgPct"], reverse=True)

    print("· CNBC: 黄金 / WTI / 美元指数 / BTC")
    cq = cnbc_quotes(["@GC.1", "@CL.1", ".DXY", "BTC="])
    def cq_item(sym, decimals):
        q = cq.get(sym) or {}
        return {"value": q.get("price"), "chg": q.get("chg"), "chgPct": q.get("chgPct"),
                "decimals": decimals, "name": q.get("name")}

    print("· 美国财政部: 2Y / 10Y")
    tr = treasury_curve()
    print("· alternative.me: 加密恐惧贪婪")
    fng = crypto_fng()
    print("· FRED: 联邦基金有效利率 / 核心 PCE")
    macro = fred_macro()
    print("· 富途: 综合热度榜")
    hot, hot_at = futu_heat(set(cfg.get("hotBlocklist", [])))
    print("· 新闻标题")
    news = []
    for it in cnbc_rss("https://www.cnbc.com/id/100003114/device/rss/rss.html")[:14]:
        news.append({"title": it["title"], "url": it["url"], "ts": it["ts"], "source": "CNBC"})
    for it in cnbc_rss("https://www.cnbc.com/id/20910258/device/rss/rss.html")[:8]:
        news.append({"title": it["title"], "url": it["url"], "ts": it["ts"], "source": "CNBC Markets"})
    for it in sina_news(14):
        news.append({"title": it["title"], "url": it["url"], "ts": it["ts"], "source": "新浪财经"})

    # 日历：只保留今天（香港时间）及以后的条目 —— 过去的日程不显示
    cal = []
    for c in cfg.get("calendar", []):
        try:
            d = dt.date.fromisoformat(c["date"])
        except Exception:
            continue
        if d < NOW.date():
            continue
        cal.append({"date": c["date"], "md": f"{d.month}/{d.day}",
                    "weekday": WEEKDAY_ZH[d.weekday()],
                    "tz": c.get("tz", "美东"),
                    "us": c.get("us", ""), "hk": c.get("hk", ""),
                    "usChip": c.get("usChip", ""), "hkChip": c.get("hkChip", ""),
                    "title": c["title"], "desc": c.get("desc", ""), "source": c.get("source", "")})

    spread = None
    if tr:
        spread = {"value": round(tr["y10"] - tr["y2"], 2)}

    # 核心 PCE：FRED 抓不到时退回 config 里的兜底值（手工月度更新）
    core_pce = macro.get("corePce")
    pce_source = "FRED PCEPILFE"
    if not core_pce and cfg.get("corePceFallback"):
        core_pce = dict(cfg["corePceFallback"])
        pce_source = "BEA（config 兜底）"

    data = {
        "generatedAt": NOW.isoformat(timespec="seconds"),
        "marketDate": market_date,
        "indices": indices,
        "vix": vix,
        "cryptoFng": fng,
        "metrics": {
            "us10y": {"value": tr["y10"], "chgPp": tr["y10Chg"], "date": tr["date"]} if tr else None,
            "us2y": {"value": tr["y2"], "chgPp": tr["y2Chg"], "date": tr["date"]} if tr else None,
            "spread": spread,
            "dxy": cq_item(".DXY", 3),
            "wti": cq_item("@CL.1", 2),
            "gold": cq_item("@GC.1", 2),
            "btc": cq_item("BTC=", 0),
            "fedFunds": cfg.get("fedFunds"),
            "effr": macro.get("effr"),
            "corePce": core_pce,
            "corePceSource": pce_source,
        },
        "sectors": sectors,
        "hot": hot,
        "hotAt": hot_at,
        "watchlist": watchlist,
        "calendar": cal,
        "news": news,
        "sources": ["腾讯自选股", "CNBC", "美国财政部", "Alternative.me", "富途牛牛", "FRED"],
    }

    os.makedirs(os.path.join(DATA_DIR, "history"), exist_ok=True)
    for path in [os.path.join(DATA_DIR, "latest.json"),
                 os.path.join(DATA_DIR, "history", NOW.strftime("%Y-%m-%d") + ".json"),
                 os.path.join(SITE_DIR, "data.json")]:
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
    print(f"✓ wrote {len(indices)} indices, {len(watchlist)} watchlist, {len(hot)} hot, "
          f"{len(news)} news, {len(cal)} calendar -> data/latest.json")
    missing = [k for k, v in data["metrics"].items() if not v]
    if missing:
        print("  ! missing metrics:", missing, file=sys.stderr)


if __name__ == "__main__":
    main()
