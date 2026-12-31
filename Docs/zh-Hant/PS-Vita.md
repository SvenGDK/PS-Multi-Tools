<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# PS Vita

## 遊戲庫

加入包含應用程式資料夾（例如 `PCSB00360`）或套件的資料夾。封面來自封面存放庫，背景和音樂來自遊戲備份。

大按鈕會用模擬器 Vita3K 執行遊戲。可以在 **模擬器** 頁面變更程式。

## 工具

### PS Vita 套件解壓縮工具

使用程式 pkg2zip 解壓縮套件。Vita 遊戲需要自己的 zRIF 金鑰才能使用。金鑰需自行輸入，PS Multi Tools 不會查詢金鑰。PSP 遊戲、PS1 遊戲和主題的套件不需要金鑰。

### 解密 PFS 內容

使用程式 psvpfsparser 解密遊戲資料夾中受保護的檔案。資料夾中必須有 `sce_pfs`。輸入遊戲的 zRIF 金鑰，用 NoNpDrm 建立的傾印也一樣。只有內含金鑰檔（`sealedkey`）的資料夾才不需要。

psvpfsparser 會向服務 `cma.henkaku.xyz` 查詢與檔案對應的金鑰。這項服務由第三方營運，有時可能會離線。這個程式可在 Windows 和 Linux 上執行。

### 資源檔（RCO）

顯示和儲存 RCO 檔案的圖片、聲音和文字，詳見 [PS5](PS5.md#資源檔rco)。
