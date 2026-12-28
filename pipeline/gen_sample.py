#!/usr/bin/env python3
"""生成「样例点评」：和 App 里 editorial.dart 用同一份 prompt，走本地 magpie 网关。
用法: python3 pipeline/gen_sample.py [model]
输出: data/sample_editorial.json（再拷进 app/assets/sample_editorial.json）"""
import json, os, sys, urllib.request, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
data = json.load(open(os.path.join(ROOT, "data", "latest.json"), encoding="utf-8"))
MODEL = sys.argv[1] if len(sys.argv) > 1 else "auto"
GATEWAY = "http://127.0.0.1:3425/v1/chat/completions"

SYSTEM = """你是「美股新手看板」的编辑。每天美东收盘后，你要把当天美股的变化翻译成完全不懂金融的人也能看懂的投资线索。

硬性规则：
1. 只能使用【快照】里出现的数字。快照里没有的数字（点位、涨跌、百分比、日期、指标值）一律不许写，新闻标题里出现的数字也不要引用。不确定就换一种说法，不带数字。
2. 不推荐买卖、不给目标价、不预测点位。
3. 每一段解释都按同一个套路：先说结论 → 再说机制（为什么）→ 最后说「看什么 / 验证什么」。
4. 短句、白话。专业名词第一次出现时，用一句人话解释（例：「贴现率，也就是把未来钱折回今天的尺子」）。
5. 只输出一个 JSON 对象，不要 markdown 代码块、不要注释、不要多余文字。"""

SCHEMA = """{
 "pulse": {"one": "一句话总结今天（≤150字）", "source": "来源标签，如：新华社、东方财富"},
 "indexNotes": {"INX": "标普一句话点评（≤80字）", "IXIC": "纳指点评", "DJI": "道指点评"},
 "vixNote": "VIX 解读（≤110字，含读法/阈值）",
 "fngNote": "加密恐惧贪婪解读（≤110字）",
 "sentimentSummary": "两个情绪指标合起来说明什么（≤110字）",
 "events": [ {"title": "事件标题（≤22字）", "what": "发生了什么（≤140字）", "soWhat": "所以呢（≤180字）", "source": "来源"},
             {"title": "", "what": "", "soWhat": "", "source": ""},
             {"title": "", "what": "", "soWhat": "", "source": ""} ],
 "theme": {"main": "主线（≤160字，用快照里的板块涨跌与热度榜变化说话）", "source": "来源"},
 "hotWhy": [ {"code": "对应快照热度榜的代码", "why": "为什么热（≤55字）"} ],
 "tips": ["提醒一（≤75字）", "提醒二（≤75字）"],
 "stocks": {"代码": {"latest": "最新动态（≤110字）", "fundamental": "生意与关键变量（≤130字）", "peNote": "估值贵不贵（≤65字）", "verdict": "结论先行：位置+对什么敏感+往后看什么（≤170字）"}},
 "calendarImpacts": ["与快照 calendar 同顺序的「所以呢」（≤140字）"],
 "metrics": {"us10y": "10年期解读（≤110字）", "us2y": "2年期解读", "dxy": "美元指数解读", "corePce": "核心PCE解读",
             "fedFunds": "联邦基金利率解读", "spread": "2Y-10Y利差解读", "wti": "WTI解读", "gold": "黄金解读", "btc": "比特币解读",
             "sum1": "第一组三句话（≤120字）", "sum2": "第二组三句话（≤120字）", "sum3": "第三组三句话（≤120字）",
             "chain": "记一条链就够了（≤120字）"}
}"""


def snapshot(d):
    m = d.get("metrics", {})
    return {
        "marketDate": d.get("marketDate"),
        "indices": [{"id": i["id"], "name": i["name"], "value": i["value"], "chg": i["chg"], "chgPct": i["chgPct"]} for i in d["indices"]],
        "vix": {"value": d["vix"]["value"], "chgPct": d["vix"].get("chgPct")},
        "cryptoFng": d.get("cryptoFng") and {"value": d["cryptoFng"]["value"], "label": d["cryptoFng"]["label"], "prev": d["cryptoFng"].get("prev")},
        "metrics": {
            "us10y": m["us10y"] and {"value": m["us10y"]["value"], "chgPp": m["us10y"]["chgPp"]},
            "us2y": m["us2y"] and {"value": m["us2y"]["value"], "chgPp": m["us2y"]["chgPp"]},
            "spread": m["spread"] and m["spread"]["value"],
            "dxy": m["dxy"]["value"], "wti": m["wti"]["value"], "wtiChgPct": m["wti"]["chgPct"],
            "gold": m["gold"]["value"], "goldChgPct": m["gold"]["chgPct"],
            "btc": m["btc"]["value"], "btcChgPct": m["btc"]["chgPct"],
            "fedFunds": m.get("fedFunds"), "corePce": m.get("corePce"),
        },
        "sectors": d.get("sectors"),
        "hot": [{"rank": h["rank"], "code": h["code"], "name": h["name"], "price": h["price"], "chgPct": h["chgPct"], "heat": h["heat"]} for h in d.get("hot", [])],
        "watchlist": [{k: w.get(k) for k in ("code", "name", "price", "chgPct", "hi52", "lo52", "pos52", "pe", "ma5", "ma20", "ma60", "vol", "volAvg5")} for w in d.get("watchlist", [])],
        "calendar": [{"date": c["date"], "title": c["title"], "desc": c["desc"]} for c in d.get("calendar", [])],
    }


def main():
    snap = json.dumps(snapshot(data), ensure_ascii=False)
    news = "\n".join(f"- [{n['source']}] {n['title']}" for n in data.get("news", [])[:24])
    user = f"""【快照】（唯一允许使用的数字来源）
{snap}

【今日新闻标题】（用来判断"发生了什么"，标题里没有的事不要编）
{news}

请按下面的 JSON 结构输出今天的内容（键名必须一致；stocks 的键必须是快照 watchlist 里每一只股票的代码；hotWhy 的 code 必须是热度榜里的代码；calendarImpacts 顺序与 calendar 一致）：
{SCHEMA}"""
    body = json.dumps({
        "model": MODEL,
        "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": user}],
        "temperature": 0.4, "stream": False,
    }, ensure_ascii=False).encode()
    req = urllib.request.Request(GATEWAY, data=body, headers={"Content-Type": "application/json", "Authorization": "Bearer magpie"})
    with urllib.request.urlopen(req, timeout=300) as r:
        resp = json.loads(r.read())
    content = resp["choices"][0]["message"]["content"]
    txt = content.strip()
    m = re.search(r"```(?:json)?\s*([\s\S]*?)```", txt)
    if m:
        txt = m.group(1).strip()
    ed = json.loads(txt[txt.index("{"): txt.rindex("}") + 1])
    out = os.path.join(ROOT, "data", "sample_editorial.json")
    json.dump(ed, open(out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print("wrote", out, "keys:", list(ed.keys()))


if __name__ == "__main__":
    main()
