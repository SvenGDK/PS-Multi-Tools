<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## 遊戲庫

加入包含光碟映像檔的資料夾：BIN 加 CUE、ISO，以及 POPS 用的 VCD 檔案。有多個 BIN 檔的遊戲會顯示為一個項目。

- 標題和地區由光碟上的標題 ID 決定。封面和遊戲資料來自 psxdatacenter.com，並會保留供之後使用。
- 大按鈕會用模擬器執行遊戲。第一次使用時要選擇程式，例如 DuckStation。之後可以在 **模擬器** 頁面變更。
- **更多操作** 可以轉換遊戲、顯示遊戲的網頁、複製檔案，以及為 PSX DVR 建立專案。
- 如果光碟在一般的位置沒有標題 ID，**在整個檔案中搜尋 ID** 會讀取整個映像檔。

## 工具

### BIN/CUE 轉換工具

| 操作 | 結果 |
| --- | --- |
| 將軌道轉為 ISO 和 WAV | 每個軌道各存為一個檔案，資料存為 ISO，聲音存為 WAV |
| 合併為一個 BIN | 包含所有軌道的一個 BIN 檔，以及新的 CUE 檔 |
| 依軌道分割 | 每個軌道一個 BIN 檔，以及新的 CUE 檔 |
| 建立 TOC | TOC 檔。遊戲含有音軌時，PS4 的 PS1 套件需要這個檔案 |

選擇 CUE 檔，程式會透過它們找到 BIN 檔。沒有 CUE 檔的 BIN 檔視為一個資料軌。如果沒有選擇資料夾，新檔案會寫入來源檔案所在的資料夾。

### POPS 轉換工具

建立 VCD 檔案，也就是 PS2 和 PSX 上的 PS1 模擬器 POPS 所用的格式，也可以將它們轉換回 BIN 和 CUE。

| 選項 | 用途 |
| --- | --- |
| 軌道的起點 | 音樂太早或太晚播放的遊戲 |
| 將影像模式改為 NTSC 並移動畫面（vmode） | 畫面偏移或全黑的 PAL 遊戲 |
| 啟用金手指（trainer） | 三個已知版本中的隱藏測試選單 |

在硬碟上，POPS 需要的檔案名稱是 `IMAGE0.VCD`。POPStarter 接受任何名稱。

### 更多工具

- **記憶卡** 可將 PS3 記憶卡轉接器中的 PS1 記憶卡另存為映像檔，詳見 [PS2](PS2.md#記憶卡)。
- **PS Classics 套件** 可建立 PS4 或 PS5 套件，詳見[適用於所有主機的工具](Tools-for-all-consoles.md#ps-classics-套件)。
- **光碟燒錄工具** 可將映像檔寫入 CD-R，詳見[適用於所有主機的工具](Tools-for-all-consoles.md#光碟燒錄工具)。
