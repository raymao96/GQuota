# Web Adapter 遠端純資料規則格式說明（`adapter_rules_v1.json`）

本文件說明 GQuota 純網頁配額配接器（`AntigravityWebAdapterV1` 與 `GeminiWebAdapterV1`）所使用的遠端規則檔 `adapter_rules_v1.json` 欄位規格與安全限制。

## 安全與合規原則
- **純資料熱更新**：規則檔僅允許 HTTPS 候選網址與純文字關鍵字／錨點，**嚴禁**下發或執行任何 JavaScript 程式碼。
- **網域白名單**：
  - `gemini.candidateURLs` 僅接受 `https://gemini.google.com/...`
  - `antigravity.candidateURLs` 僅接受 `https://antigravity.google.com/...`
  - 不符合 HTTPS 或非白名單網域的規則會被 `WebAdapterRulesService` 直接拒絕，並保留既有快取或退回編譯期預設值（`WebAdapterRules.builtInDefault`）。
- **大小與長度上限**：
  - 單檔大小上限：256 KB
  - 每個服務的 `candidateURLs` 上限：12 筆
  - 每個關鍵字陣列上限：48 筆（單筆長度上限 128 字元，不可含換行或 `\0`）
- **快取與降級**：
  - 本地快取 TTL：6 小時
  - 失敗重試冷卻：5 分鐘
  - 支援 `ETag` / `If-None-Match`（HTTP `304` 不重複下載）
  - 離線或遠端異常時自動保留本地快取或退回 `builtInDefault`

## 頂層欄位
| 欄位 | 型別 | 說明 |
| --- | --- | --- |
| `schemaVersion` | `Int` | 規則結構版本，目前固定為 `1`。 |
| `updatedAt` | `String` | 更新日期標籤（例如 `"2026-12-23"`），會組成 `rules_version`（如 `v1-2026-12-23`）寫入脫敏診斷摘要。 |
| `gemini` | `Object` | Gemini 網頁配額配接器規則。 |
| `antigravity` | `Object` | Antigravity 網頁配額配接器規則。 |

## 服務規則欄位（`gemini` / `antigravity`）
| 欄位 | 型別 | 說明 |
| --- | --- | --- |
| `candidateURLs` | `[String]` | 依優先序排列的候選 HTTPS 網址；執行期會把「上次成功抓到額度的網址」自動排到首位。 |
| `navigationTabKeywords` | `[String]` | 設定側欄候選分頁關鍵字（依優先序巡覽，每輪最多巡覽 5 個未點擊分頁）；成功後會快取命中關鍵字並於下次優先點擊。 |
| `settingsButtonKeywords` | `[String]` | 主畫面開啟設定彈窗的按鈕文字／`aria-label` 關鍵字。 |
| `domAnchors` | `[String]` | 用於辨識額度面板已載入及跨框架／Shadow DOM 擷取額度區段的錨點文字（須搭配 `%` 與時間區間特徵）。 |
| `rpcKeywords` | `[String]` | 被動攔截 `fetch` / `XHR` `$rpc` 或 GraphQL 回應與掃描 SSR `<script>` 的關鍵字。 |
