<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## 遊戲庫

加入包含套件（`.pkg`）或已解壓縮應用程式的資料夾。篩選條件可分別顯示遊戲、更新檔和追加內容。

- 大按鈕會解壓縮套件，或用模擬器執行已解壓縮的遊戲。
- **商店資訊** 會顯示 PlayStation Store 中的資訊。
- **更多操作** 包含套件資訊、PARAM.SFO 編輯器、複製、重新命名，以及可用於該項目的其他功能。
- 如果所選遊戲有標題音樂，就會播放。

## 工具

### PS4 套件解壓縮工具

解壓縮偽簽章套件中的檔案。零售版套件需要建立套件時所用的通行碼，共 32 個字元。如果沒有選擇目標資料夾，檔案會儲存到套件旁的資料夾。

| 資料夾結構 | 結果 |
| --- | --- |
| 單一資料夾 | PS4 使用的檔案結構，內含 `sce_sys`。模擬器和遊戲庫都能讀取 |
| Image0 和 Sc0 | 程式檔案和系統檔案位於不同的資料夾，與 Sony 工具寫入的方式相同 |

### PS Classics 套件

用您自己的 PS1、PS2 或 PSP 遊戲建立套件。詳見[適用於所有主機的工具](Tools-for-all-consoles.md#ps-classics-套件)。

### PPPwn

啟動適用於韌體 7.50 至 11.00 的網路漏洞 PPPwn。

1. 用網路線將 PS4 連接到這台電腦，可以直接連接或透過交換器。
2. 選擇乙太網路介面卡和 PS4 的韌體。
3. 按 **啟動 PPPwn**。
4. 在 PS4 上開啟「設定」>「網路」>「設定網際網路連線」>「使用LAN連接線」>「自訂」>「PPPoE」。輸入任意的使用者名稱和密碼，然後測試連線。

Windows 需要驅動程式 [Npcap](https://npcap.com/#download)。缺少驅動程式時，可以從頁面開啟下載。在 Linux 和 macOS 上，要使用這項功能，必須以系統管理員權限啟動 PS Multi Tools。這項功能無法在 FreeBSD 上使用。

如果最初幾次嘗試失敗，開啟 **持續重試直到成功**。第一次啟動時，GoldHEN 必須在 USB 隨身碟上。頁面底部的按鈕可以複製或下載它。

### USB 隨身碟寫入工具

將 `exfathax.img` 等映像檔寫入 USB 隨身碟，並將結果與映像檔比對。

- 只列出卸除式 USB 隨身碟。硬碟、SSD 和目前系統所在的磁碟機絕不會出現。
- 隨身碟上的所有內容都會抹除。確認訊息會顯示隨身碟的名稱和大小。
- 開始寫入時，會要求系統管理員權限。

### PUP 解包工具

將 PS4 或 PS5 已解密的系統更新檔（`.PUP.dec` 或 `.PUP`）拆成各個部分。檔案必須先在主機上解密。

### 商店資訊

依內容 ID 顯示商品的標題、說明、價格和圖片。選擇商品所屬地區的商店。

## 主機

**主機** 分頁包含 [PKG 傳送工具](PS5.md#pkg-傳送工具)、[Payload 傳送工具](PS5.md#payload-傳送工具)、[FTP 瀏覽器](Tools-for-all-consoles.md#ftp-瀏覽器)和[螢幕截圖與影片](Tools-for-all-consoles.md#螢幕截圖與影片)。GoldHEN 為這些工具提供所需的服務，詳見[連線到主機](Connect-a-console.md)。
