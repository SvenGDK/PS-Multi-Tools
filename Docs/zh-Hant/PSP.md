<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## 遊戲庫

加入包含光碟映像檔（`.iso`、`.cso`、`.zso`）、已解壓縮的光碟、自製程式（`EBOOT.PBP`）或套件的資料夾。遊戲庫會顯示圖示、背景、音樂、版本和所需韌體。

大按鈕會用模擬器執行遊戲。第一次使用時要選擇程式，通常是 PPSSPP。之後可以在 **模擬器** 頁面變更。

## 工具

### CSO 轉換工具

壓縮光碟映像檔，也可以再將它們解壓縮。

| 選項 | 說明 |
| --- | --- |
| CSO | 適用於所有自製韌體和模擬器 |
| ZSO | 載入較快，但需要較新的自製韌體或 PPSSPP |
| 壓縮等級 | 1 的速度快，9 產生的檔案最小 |
| 區塊大小 | 2 KB 適用於所有情況。較大的區塊可讓檔案更小，但不是所有程式都能讀取 |

解壓縮時可以讀取 CSO、ZSO 和 DAX。

### PBP 打包工具

- **解包 PBP** 會儲存 `EBOOT.PBP` 的各個部分：PARAM.SFO、圖示、背景、聲音和程式資料。
- **建立 PBP** 會用個別的檔案建立 PBP 檔案。只有 PARAM.SFO 是必要的，空白的欄位會略過。

### PBP 與 ISO 轉換工具

將光碟映像檔打包成已簽署的 `EBOOT.PBP`，也可以從這種檔案中解壓縮出映像檔。轉換使用程式 IsoPbpConverter，只能在 Windows 上執行。
