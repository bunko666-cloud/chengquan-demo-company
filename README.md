# 澄泉居家服務 範例資料庫（chengquan-demo-company）

虛構公司「澄泉居家服務股份有限公司」的範例資料庫，用來示範四個 PostgreSQL 19 擴充如何共用同一套公司資料：台灣藍鵲 lanque、赤腹松鼠 chifusongshu、石虎 shihu、台灣黑熊 heixiong。

這是[青嵐照明共用範例資料庫](https://github.com/bunko666-cloud/qinglan-demo-company)的姊妹範例公司。青嵐照明是製造業，以週為單位；澄泉居家服務是到府服務業，以日與營業分鐘為單位。

**所有公司、客戶、供應商、員工與交易都是虛構的。**

## English summary

This repository is a fictional sample company database, Chengquan Home Services Co., Ltd. (澄泉居家服務股份有限公司), a home appliance installation, repair and maintenance service company in Taichung. It shows four PostgreSQL 19 extensions working on the same data: [lanque](https://github.com/bunko666-cloud/lanque) (business calendar, working-time SLA, range algebra), [chifusongshu](https://github.com/bunko666-cloud/chifusongshu) (daily aligned arrays, slices, JSONB conversion), [shihu](https://github.com/bunko666-cloud/shihu) (array statistics) and [heixiong](https://github.com/bunko666-cloud/heixiong) (outliers, regression, two-sample tests).

It is the sibling of the [Qinglan Lighting demo database](https://github.com/bunko666-cloud/qinglan-demo-company) and uses the same four-schema layout.

The period is 2026-10-01 to 2026-12-31, 92 days with 63 business days. Service tickets are dispatched to technicians in business minutes; visits consume parts; visits are billed and paid; journal entries follow. Sixteen reconciliation checks tie inventory, AR, AP, cash, the general ledger, daily arrays and technician time ranges together.

Requirements: PostgreSQL 19, and lanque 0.2.0, chifusongshu 0.2.0, shihu 0.1.0 and heixiong 0.1.1. Create an empty database yourself, install the extensions, then run `./build.sh -d <database>` or load `dump/chengquan-demo-company.sql` with `./load_dump.sh`. The scripts never create or drop a database; a build only recreates the four `demo_*` schemas in the database you name. Connection settings come from the usual libpq environment variables or from `-h`, `-p`, `-U` and `-d`.

The planted cases are separated in `answers/`, so you can explore the data first. All data is fictional. License: PostgreSQL License.

## 環境

- 建置與驗證環境：PostgreSQL 19.0（Debian 19.0-2.pgdg13+1），linux x86_64。
- 擴充版本：
  - [lanque 0.2.0](https://github.com/bunko666-cloud/lanque/releases/tag/v0.2.0)
  - [chifusongshu 0.2.0](https://github.com/bunko666-cloud/chifusongshu/releases/tag/v0.2.0)
  - [shihu 0.1.0](https://github.com/bunko666-cloud/shihu/releases/tag/v0.1.0)
  - [heixiong 0.1.1](https://github.com/bunko666-cloud/heixiong/releases/tag/v0.1.1)
- chifusongshu 的 Release 附有 pg19 linux x86_64 套件。lanque、shihu、heixiong 的 Release 沒有附套件，需要從版本標籤的原始碼建置。

## 公司設定

- 行業：冷氣與家電到府安裝、維修、保養、清洗。
- 地點：臺中，3 個服務站：R1 市區站、R2 大里站、R3 豐原站。
- 幣別：新台幣，金額為整數元。
- 期間：2026-10-01 至 2026-12-31，共 92 天，其中營業日 63 天。
- 上班時間：08:30–17:30，午休 12:00–13:00，每個營業日 480 分鐘，時區 Asia/Taipei。
- 規模：技師 8 名、內勤 7 名，合約客戶 6 家、散客 900 位，供應商 3 家、零件 12 種。期間內報修單 1,074 張、到府 1,139 次。
- 合約客戶的到府時效：A 級 240 營業分鐘、B 級 480 營業分鐘。散客的內部目標是 960 營業分鐘。

## 流程

1. 客服接到報修單。
2. 台灣藍鵲計算營業時間內的回應分鐘，派工時用 `lanque_sla_add_minutes` 排出到府時間。
3. 技師到府，使用零件並扣減庫存。台灣藍鵲的時段合併與重疊函式用來檢查技師的時段。
4. 開立帳單：散客完工當天開單並收款；合約客戶在每月最後一個營業日（`lanque_month_end_business_day`）月結。合約扣款依照舊派工系統的判定。
5. 採購零件、支付供應商貨款、發放薪資，產生現金異動與分錄。
6. 各站每天交日報。
7. 赤腹松鼠把每日明細對齊成 92 格陣列；石虎計算陣列的摘要與百分位；台灣黑熊找離群日、做迴歸與兩組比較。

## 使用的擴充與函式

| 擴充 | 版本 | 函式 | 用途 |
|---|---|---|---|
| [lanque](https://github.com/bunko666-cloud/lanque/releases/tag/v0.2.0) | 0.2.0 | `lanque_tw_holidays`、`lanque_business_days_series`、`lanque_is_business_day` | 假日、營業日與行事曆 |
| | | `lanque_sla_minutes`、`lanque_sla_add_minutes`、`lanque_sla_breach_minutes` | 營業時間內的回應分鐘與到府時間 |
| | | `lanque_month_end_business_day`、`lanque_add_business_days`、`lanque_next_business_day` | 月結日、發薪日、順延與提前 |
| | | `lanque_range_merge`、`lanque_range_overlap_seconds`、`lanque_range_total_seconds` | 技師時段合併與重疊 |
| [chifusongshu](https://github.com/bunko666-cloud/chifusongshu/releases/tag/v0.2.0) | 0.2.0 | `cfs_align_agg` | 每日明細對齊成 92 格陣列 |
| | | `cfs_slice`、`cfs_to_jsonb` | 切片與轉成 JSONB |
| | | `cfs_pivot_ddl` | 直轉橫暫存表的 DDL |
| [shihu](https://github.com/bunko666-cloud/shihu/releases/tag/v0.1.0) | 0.1.0 | `shihu_summary`、`shihu_percentile`、`shihu_median` | 回應分鐘與每日件數的摘要 |
| | | `shihu_sum`、`shihu_null_count` | 陣列合計與缺值數 |
| [heixiong](https://github.com/bunko666-cloud/heixiong/releases/tag/v0.1.1) | 0.1.1 | `heixiong_outliers_mad` | 營業日每日報修數的離群日 |
| | | `heixiong_ols`、`heixiong_spearman` | 報修數與回應時間的關係 |
| | | `heixiong_mann_whitney`、`heixiong_welch_t` | 新進技師與其他技師的工時比 |

## Schema

| Schema | 內容 |
|---|---|
| `demo_src` | 主檔、服務站、行事曆、上班時間、合約與時效規則、價目、參數、期初（27 張表） |
| `demo_txn` | 報修單、到府、用料、庫存異動、採購、帳單、收付款、薪資、現金異動、分錄、舊系統結果、日報、擴充結果（19 張表） |
| `demo_if` | 給各擴充的輸入 view、擴充輸出的整理，以及共用期間指標 `v_period_metrics`（20 個 view） |
| `demo_check` | 餘額、對帳、稽核結果與總覽（7 個 view；載入答案後另有 2 個） |

`demo_if.v_period_metrics` 是期間指標的唯一來源，口徑與青嵐照明相同：營收是總帳淨營收，平均存貨是（期初＋期末）÷ 2。

## 安裝

1. 安裝 PostgreSQL 19。
2. 安裝四個擴充。腳本會下載 chifusongshu 0.2.0 套件並核對 sha256，並從版本標籤下載 lanque 0.2.0、shihu 0.1.0、heixiong 0.1.1 的原始碼，用 cargo-pgrx 0.19.5 建置。需要 git、curl、tar、Rust 工具鏈與 cargo-pgrx。寫入 PostgreSQL 安裝目錄通常需要系統管理員權限，請以系統管理員身分執行：

       ./install_extensions.sh

   也可以依照各擴充 README 的說明自行安裝。
3. 自己建立一個空資料庫，並在其中安裝擴充。`CREATE EXTENSION` 需要超級使用者權限：

       createdb chengquan_demo
       psql -d chengquan_demo -c "CREATE EXTENSION lanque; CREATE EXTENSION chifusongshu; CREATE EXTENSION shihu; CREATE EXTENSION heixiong;"

4. 擇一載入資料：

       ./build.sh -d chengquan_demo              # 從 SQL 重建
       ./load_dump.sh -d chengquan_demo          # 載入預先產生的 dump

連線可用環境變數 `PGHOST`、`PGPORT`、`PGUSER`、`PGDATABASE`，或參數 `-h`、`-p`、`-U`、`-d`。

腳本不會建立或刪除資料庫。`build.sh` 與 `load_dump.sh` 只會移除並重建所指定資料庫中的 `demo_src`、`demo_txn`、`demo_if`、`demo_check` 四個 schema。

## 答案

資料中放了一些可以從資料裡察覺的情況。答案與比對放在 `answers/`，預設建置與 dump 不含答案，方便先自行探索。探索完再執行：

    ./build.sh -d chengquan_demo --answers

這會載入答案，並顯示每個案件是否被對應的檢查找到，以及有沒有預期之外的發現。

## 範例查詢與實際輸出

完整輸出在 `examples/extension_outputs.txt`，查詢在 `examples/extension_outputs.sql`。

| 查詢 | 實際輸出（節錄） |
|---|---|
| 藍鵲行事曆 | 期間內假日 10/09、10/10、10/26、12/25，營業日 63 天 |
| `shihu_summary` 各等級到府分鐘 | A 級 102 張，中位數 111，P90 169.6；B 級 150 張，中位數 208.5，P90 322；散客 795 張，中位數 594，P90 816.6 |
| `heixiong_outliers_mad` | 2026-11-10 報修 27 張，營業日中位數 15，修正 z 8.09 |
| `heixiong_mann_whitney` | 新進技師 100 次，中位數 1.2472；其他技師 323 次，中位數 1.0133；`significant: true` |
| `heixiong_ols` | 63 個營業日，斜率 25.85，`r2: 0.395`，Spearman 0.316 |
| `cfs_align_agg` 對照營業日 | R3 在 2026-11-18、11-19、11-20 沒有日報 |
| `cfs_slice`、`cfs_to_jsonb` | 全公司 11/30 至 12/04 每日完工件數 18、19、20、12、14 |
| `lanque_range_merge` | T04 在 2026-11-23 原始 21,480 秒，合併後 18,660 秒 |

總覽：

    SELECT * FROM demo_check.v_company_overview;

報修單 1,074 張，到府 1,139 次，營收 2,535,456，應收 214,174，應付 271,055，期末存貨 157,645，期末現金 1,523,923。合約單依正確行事曆計算的超時是 0 張，舊派工系統判定的超時是 3 張。

## 檢查

`demo_check.v_reconcile` 有 16 項對帳，包括庫存數量、零件領用、應收、應付、現金、營收、帳單完整、扣款、分錄平衡、存貨金額、每日陣列合計、技師時段、日報與期間。結果在 `examples/checks.txt`。

## 使用時要注意的地方

- **舊派工系統的行事曆比較舊。** `demo_src.legacy_holiday` 只列 10/09、10/10，合約扣款依照 `demo_txn.legacy_sla_result` 這張舊系統結果。正確的行事曆由藍鵲產生，兩者在 `demo_if.v_sla` 並列。
- **`lanque_sla_add_minutes` 加上 0 分鐘時，不會把非營業時間推到營業時間。** 本資料庫先把起點推到營業時間內再加。
- **`lanque_next_business_day` 對營業日回傳當天。** 本資料庫只用它處理非營業日的順延。
- 時間戳記都帶時區，營業時間以 Asia/Taipei 計算。

## 授權

本資料庫與 SQL 採用 PostgreSQL License，見 `LICENSE`。四個擴充各有自己的授權。
