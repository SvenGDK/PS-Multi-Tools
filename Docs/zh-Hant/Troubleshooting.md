<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# 疑難排解

## 程式無法啟動

| 系統 | 做法 |
| --- | --- |
| Windows | 先將整個壓縮檔解壓縮。不要在壓縮檔內啟動程式。 |
| Linux | 執行適用於您發行版的安裝指令碼，詳見[安裝](Installation.md)。在終端機中啟動程式，即可查看訊息。`Couldn't find a valid ICU package` 表示缺少套件 `libicu`。 |
| macOS | 「未打開 PSMultiTools.app」：按 **完成**，然後在 **系統設定 > 隱私權與安全性** 中按 **強制打開**。如果在第一次啟動之前將檔案加入程式，就會出現「PSMultiTools.app 已損毀」。用 `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app` 移除下載標記。 |
| FreeBSD | 用 `kldstat` 檢查模組 `linux64.ko` 是否已載入。`service linux start` 會載入它。 |
| Android | 應用程式需要 Android 8 或更新版本。「應用程式套件與現有套件衝突，因此未能完成安裝」表示裝置上已有簽章不同的版本，例如您自己建置的版本。先將該版本解除安裝。 |
| iPhone 和 iPad | 「未受信任開發者」：在 **設定 > 一般 > VPN 與裝置管理** 中信任您的 Apple 帳號。「需要開發者模式」：在 **設定 > 隱私權與安全性** 中開啟。「無法驗證 App」：將裝置連線到網際網路，然後再試一次。「PS Multi Tools」無法再使用：簽章的 7 天期限已過，[續簽應用程式](Installation.md#續簽或更新應用程式)。 |

## 無法在 iPhone 或 iPad 上安裝應用程式

| 問題 | 做法 |
| --- | --- |
| 電腦找不到裝置 | 將裝置解鎖，然後輕觸 **信任**。試試其他連接線。在 Windows 上，PS Multi Tools 需要 Microsoft Store 的應用程式 Apple 裝置 (Apple Devices)。將這個應用程式開啟一次。Sideloadly 則需要 Apple 網頁上的 iTunes 和 iCloud。 |
| 「This device has reached the maximum number of installed apps using a free developer profile」 | 免費的 Apple 帳號只允許在一台裝置上側載三個應用程式。從其他應用程式中刪除一個。 |
| 「Your maximum App ID limit has been reached」 | 免費的 Apple 帳號在 7 天內可以簽署十個不同的應用程式。等待幾天，或使用其他 Apple 帳號。 |
| 「Could not find AltServer」 | 在電腦上啟動 AltServer。裝置必須位於同一個 Wi-Fi 網路，或用連接線連接。 |
| 無法登入您的 Apple 帳號 | 在 [account.apple.com](https://account.apple.com) 檢查密碼。然後更新 PS Multi Tools 或您使用的其他程式。Apple 有時會變更登入方式。 |
| 「Apple 已鎖定這個帳號」 | 在 [iforgot.apple.com](https://iforgot.apple.com) 解鎖，或使用其他帳號。例如，輸入錯誤的密碼後，或長時間沒有登入後，Apple 會鎖定帳號。 |
| 「用來向 Apple 識別這台電腦的伺服器，目前都無法使用」 | 這些伺服器由志工營運。稍後再試，或使用其他程式。 |
| 您的帳號中憑證過多 | PS Multi Tools 會顯示您帳號中的憑證。選擇一個可以取代的舊憑證。用該憑證安裝的應用程式會無法使用，重新安裝後才能再次使用。 |

[安裝](Installation.md#iphone-和-ipad)說明了每個步驟。

## 無法用連接線在 Android 裝置上安裝應用程式

| 問題 | 做法 |
| --- | --- |
| 電腦找不到裝置 | 在開發人員選項中開啟 **USB 偵錯**，並使用能夠傳輸資料的連接線。有些製造商會在自己的網頁上提供 Windows 驅動程式。 |
| 「在裝置上允許 USB 偵錯」 | 將裝置解鎖，並在裝置詢問時選擇允許。如果沒有出現詢問，拔除連接線，然後重新連接。 |
| Linux 上的「您的使用者沒有使用這台裝置的權限」 | 安裝含有 udev 規則的套件，例如 Debian 和 Ubuntu 上的 `android-sdk-platform-tools-common`，或 Arch 上的 `android-udev`。然後重新連接裝置。 |
| 「裝置未允許安裝」 | 裝置詢問時，選擇允許。如果是小米的裝置，在開發人員選項中開啟 **透過 USB 安裝**。 |

## 工具顯示缺少程式或檔案

訊息會指出檔案及其資料夾。將檔案複製到那裡，或下載完整版本，其中包含的檔案比更新多。
有些程式屬於 Sony，不包含在 PS Multi Tools 中。詳見[外部程式](External-programs.md)。

防毒軟體可能會刪除其中一些程式，因為它們會變更執行檔或磁碟機。還原檔案，並將 PS Multi Tools 的資料夾加入例外清單。

## 在 Linux 和 FreeBSD 上沒有聲音或影片

在 Linux 上，安裝 VLC，詳見[安裝](Installation.md)。PS Multi Tools 會使用它的函式庫。沒有這些函式庫時，如果已安裝 `mpv`、`ffplay` 或 `cvlc` 其中之一，就會用它播放聲音。
在 FreeBSD 上，安裝 `ffmpeg` 或 `mpv`。在程式內無法播放影片。

## macOS 顯示程式需要 Rosetta

Wine 和部分模擬器是為 Intel 處理器製作的。在終端機中輸入一次 `softwareupdate --install-rosetta`。

## macOS 從暫存資料夾啟動程式

在您用 Finder 移動 `PSMultiTools.app` 之前，都會發生這種情況。結束程式，將它移到「應用程式」資料夾（`Applications`），再從那裡啟動。否則更新和 `Tools` 中的檔案無法正常運作。

## 程式內的頁面一片空白

這些頁面需要系統的網頁檢視元件：在 Windows 上為 WebView2（Windows 11 已內含，Windows 10 可從 [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/) 取得），在 Linux 上為 WebKitGTK。如果沒有這個元件，頁面會顯示用來開啟瀏覽器的按鈕；在 FreeBSD 上則一律如此。

## 下載失敗

- 「伺服器上已沒有這個檔案」：專案已移除這個檔案。用箭頭按鈕開啟專案頁面。
- 「這個版本沒有設定下載伺服器的網址」：在 **設定 > 下載** 中輸入網址，或使用官方版本。
- 「下載檔案的總和檢查碼錯誤」：傳輸的資料已損壞。重新開始下載。

## 回報問題

1. 開啟 **關於 > 記錄檔**。最新的檔案帶有今天的日期。在 Android 應用程式中可以儲存或分享它，在 iPhone 和 iPad 應用程式中則可以分享它。
2. 開啟 **關於 > 回報問題**，並說明操作步驟、您的系統和版本。
3. 附上記錄檔。其中包含您檔案的路徑，因此先移除您不想分享的內容。
