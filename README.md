# 美股新手看板（自建版）

复刻 [us-stock-dashboard-1hz.pages.dev](https://us-stock-dashboard-1hz.pages.dev/)：每日美股简报 + 安卓 App。

- `pipeline/collect.py`：每天 06:30 HKT 抓数（腾讯自选股 / CNBC / 美国财政部 / Alternative.me / 富途网页热度榜 / 新闻标题）→ `data/latest.json`、`site/data.json`。纯标准库，0 API key。
- `site/`：GitHub Pages（`data.json` 的 CDN 地址）。
- `app/`：Flutter 安卓 App。8 个模块 1:1 复刻原站样式；AI 点评用**用户自己的 API Key**在手机上生成（OpenAI 兼容接口），数字逐项对照快照校验。
- `.github/workflows/daily.yml`：每天定时抓数 → 提交 → 部署 Pages。

## App 使用

设置（右上角 ⚙）里填 Base URL / 模型名 / API Key 即可生成点评；不填 Key 也能看全部数字。
