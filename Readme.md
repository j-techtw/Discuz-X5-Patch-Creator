# DiscuzPatchCreator 使用說明

DiscuzPatchCreator 是一款在 macOS 上執行的 Python 命令列工具，可比較兩個 Discuz! X 安裝包（ZIP）的差異，並將新增或變更的檔案整理成補丁包，協助將舊版本升級至新版本。

本專案另附 Windows 批次檔版本 `DiscuzPatchCreator.bat`。原始 BAT 工具由[作者於 Discuz! 論壇分享](https://www.dismall.com/thread-29302-1-1.html)，適用於 Windows；本專案的 Python 腳本則適用於 macOS。

## 功能

- 透過下載網址取得舊版與新版 Discuz! X ZIP 安裝包。
- 比較兩個版本的檔案，整理新增、變更及刪除項目。
- 產生補丁 ZIP，並附上刪除清單及套用說明。

## 執行環境

- macOS
- Python 3.9 或更新版本（程式使用 Python 3.9 起支援的型別標註語法）
- 可連線至提供 ZIP 檔案的網址

## 使用方式

### 互動模式

在終端機切換至腳本所在資料夾，執行：

```bash
python3 DiscuzPatchCreator.py
```

依畫面提示，先後輸入舊版本與新版本 ZIP 的下載網址。程式會下載檔案、解壓縮、比較差異並產生補丁包。

### 使用命令列參數

```bash
python3 DiscuzPatchCreator.py --old-url "舊版本 ZIP 下載網址" --new-url "新版本 ZIP 下載網址"
```

### 使用 GitHub Actions

若專案位於 GitHub，亦可透過 Actions 頁面產生補丁：

1. 開啟 repository 的 **Actions** 頁面，選擇「建立 Discuz! X 補丁」工作流程。
2. 按 **Run workflow**，輸入舊版與新版 ZIP 的直接下載網址後執行。
3. 工作完成後，開啟該次執行建立的 GitHub Release，下載其中的補丁 ZIP。

每次執行會建立獨立 Release，補丁 ZIP 作為 Release 附件保存。GitHub 每個 Release 最多可有 1,000 個附件，單一附件須小於 2 GiB；Release 附件總容量與下載頻寬沒有總量上限。工作流程使用 GitHub 託管的 Ubuntu runner；公開 repository 的標準 runner使用免費，仍受 GitHub 平台的工作時間限制。

| 參數 | 說明 |
|------|------|
| `--old-url`、`-OldUrl` | 舊版本 ZIP 的下載網址 |
| `--new-url`、`-NewUrl` | 新版本 ZIP 的下載網址 |
| `--keep-work`、`-KeepWork` | 保留解壓縮後的工作目錄，方便檢查；預設會在完成後刪除 |

例如：

```bash
python3 DiscuzPatchCreator.py \
  --old-url "https://gitee.com/Discuz/DiscuzX/releases/download/v3.5-20260504/Discuz_X3.5_SC_UTF8_20260504.zip" \
  --new-url "https://gitee.com/Discuz/DiscuzX/attach_files/2979888/download"
```

## 取得下載網址

請提供可直接下載 ZIP 檔案的網址。Gitee 附件下載網址通常採用以下格式（`<id>` 為附件編號）：

```text
https://gitee.com/Discuz/DiscuzX/attach_files/<id>/download
```

可登入 Gitee，前往 [Discuz! X 附件頁面](https://gitee.com/Discuz/DiscuzX/attach_files)，找到所需版本後複製下載連結。

## 輸出檔案

補丁包會存放在腳本所在資料夾，檔名格式如下：

```text
patch_<舊檔名>_to_<新檔名>.zip
```

補丁包內容：

| 內容 | 說明 |
|------|------|
| 各目錄中的檔案 | 新增或變更的檔案，沿用原本的目錄結構 |
| `deleted_files.txt` | 已從新版移除的檔案相對路徑；套用升級時需依清單刪除 |
| `patch_info.txt` | 補丁產生時間、版本檔名、下載網址、差異統計及套用步驟 |

## 套用補丁

1. 建議先備份網站檔案與資料庫。
2. 將補丁 ZIP 中除了 `deleted_files.txt` 和 `patch_info.txt` 以外的檔案，依原有目錄結構複製到 Discuz! 站台根目錄並覆寫。
3. 若補丁內有 `deleted_files.txt`，請依清單中的相對路徑刪除對應檔案。
4. 如需進行其他升級作業，請依照 Discuz! 官方提供的升級流程處理。

## 暫存目錄

程式會在腳本所在資料夾建立以下目錄：

| 目錄 | 用途 | 執行後處理 |
|------|------|------|
| `_cache` | 存放已下載的 ZIP；若檔案已存在便會略過下載 | 保留，供下次執行使用 |
| `_work` | 存放解壓縮後的新舊版本檔案 | 預設刪除；使用 `--keep-work` 可保留 |
| `_patch` | 暫存準備打包的補丁檔案 | 刪除 |

## Python 腳本說明

`DiscuzPatchCreator.py` 是本工具的 Python 腳本，負責下載與快取安裝包、解壓縮、比對檔案內容、建立刪除清單及輸出補丁 ZIP。腳本中的提示訊息、錯誤訊息與產生的 `patch_info.txt` 均使用台灣繁體中文。

- 修改人：森琳科技
- 執行方式：`python3 DiscuzPatchCreator.py`
- 命令列參數：`--old-url`、`--new-url`、`--keep-work`
