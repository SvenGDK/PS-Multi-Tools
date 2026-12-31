<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# 安裝

PS Multi Tools 可在 Windows、Linux、macOS 和 FreeBSD 上執行，也有 Android、iPhone 和 iPad 應用程式。程式已內含 .NET 執行階段，因此不必另外安裝。

| 系統 | 需求 |
| --- | --- |
| Windows | Windows 10 或 11，64 位元 |
| Linux | 具有桌面環境的 64 位元電腦（x86-64），2019 年或之後推出的發行版（glibc 2.28） |
| macOS | macOS 14 或更新版本，Apple Silicon 或 Intel |
| FreeBSD | FreeBSD 14 或更新版本，並啟用 Linux 相容層 |
| Android | Android 8 或更新版本的手機、摺疊裝置或平板電腦 |
| iPhone 和 iPad | iOS 17、iPadOS 17 或更新版本，一個 Apple 帳號，以及首次安裝時使用的電腦 |

## Windows

1. 從[發行頁面](https://github.com/SvenGDK/PS-Multi-Tools/releases)下載適用於 Windows 的最新版本。
2. 將壓縮檔解壓縮到您有寫入權限的資料夾，例如 `C:\PS Multi Tools`。不要使用 `C:\Program Files`，因為更新需要寫入權限。
3. 啟動 `PSMultiTools.exe`。

有些工具需要驅動程式。缺少驅動程式時，工具的頁面會告訴您：

| 驅動程式 | 用途 |
| --- | --- |
| 記憶卡轉接器（由 **記憶卡** 頁面安裝） | 實體 PS2 記憶卡 |
| [Npcap](https://npcap.com/#download) | PPPwn |
| NBD 驅動程式（由 PSX 的 **專案** 頁面安裝） | 透過網路使用 PSX 硬碟 |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | 將 PSX 的分割區顯示為磁碟機 |

有些外部程式需要 Microsoft 的 C++ 執行階段。大多數電腦上已經有第一個：

| 執行階段 | 用途 |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | 透過網路使用 PSX 硬碟 |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | 解密 PS Vita 內容 |

## Linux

1. 下載適用於 Linux 的最新版本並解壓縮，例如解壓縮到 `~/PS Multi Tools`。
2. 執行適用於您發行版的安裝指令碼，只需執行一次。它會安裝程式所需的套件，並在應用程式選單中新增項目：

| 發行版 | 指令碼 |
| --- | --- |
| Debian、Ubuntu、Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux、Manjaro、CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. 啟動 `./PSMultiTools`，或使用應用程式選單中的項目。

這些指令碼有兩個選項。`--minimal` 只安裝程式啟動所需的套件。`--dry-run` 只顯示指令，不做任何變更。
如果您的系統沒有 `sudo`，用 `su` 切換為 root，再執行指令碼。程式仍屬於其資料夾的擁有者。

如果您想自行安裝套件，套件分為以下幾組：

| 用途 | Debian 和 Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| 啟動程式 | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| 聲音和影片 | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| 程式內的網頁 | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| 燒錄光碟 | xorriso | xorriso | libisoburn |
| PS3 的記憶卡轉接器 | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| 解密 PS Vita 內容 | libcurl4 | libcurl | curl |
| PSX 的硬碟 | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| 將光碟映像檔掛載為磁碟機 | udisks2 | udisks2 | udisks2 |
| 發行頁面壓縮檔中的模擬器 | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| 日文、韓文和中文字 | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Windows 程式 | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

除了第一列以外，其他套件都是選用的。缺少某個套件時，只有列出的功能無法使用。

程式本身可在 2019 年或之後推出的發行版上啟動。有兩個外部程式需要較新的發行版：

| 功能 | 最舊的發行版 |
| --- | --- |
| 將遊戲安裝到 PSX 的硬碟 | Debian 12、Ubuntu 22.04、Fedora 35 |
| 簽署 PS5 程式 | Debian 13、Ubuntu 24.04、Fedora 39 |

如果您透過 Wine 使用 `at9tool` 等 Windows 程式，執行一次 `./Installers/WineVCRuntimes.sh`，不要使用 sudo。它會安裝這些程式所需的 C++ 執行階段。

## macOS

1. 下載適用於您 Mac 的版本：`osx-arm64` 適用於 Apple Silicon，`osx-x64` 適用於 Intel。
2. 將它解壓縮，然後將 `PSMultiTools.app` 移到「應用程式」資料夾（`Applications`）。只有放在那裡，更新和您自己的檔案才能正常運作。
3. 啟動程式。程式沒有 Apple 的付費憑證，因此 macOS 會顯示無法驗證這個程式。按 **完成**。
4. 前往 **系統設定 > 隱私權與安全性**，向下捲動，然後按 **強制打開**。這個步驟只需要做一次。
5. macOS 會詢問是否允許程式尋找區域網路上的裝置。選擇允許，否則無法連線到任何主機。

您也可以在終端機中移除下載標記，以取代步驟 3 和 4：

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

有些功能使用 [Homebrew](https://brew.sh) 的套件：

| Homebrew 套件 | 用途 |
| --- | --- |
| `brew install libusb libusb-compat` | PS3 的記憶卡轉接器 |
| `brew install openssl@3` | 解密 PSP 程式 |
| `brew install --cask macfuse` | 將 PSX 的分割區顯示為資料夾 |
| `brew install --cask wine-stable` | `at9tool` 等 Windows 程式 |

所有內附的程式都能在 Apple 和 Intel 處理器上執行。在 Apple 處理器上，Wine 和部分模擬器需要 Rosetta，可用 `softwareupdate --install-rosetta` 安裝。

## FreeBSD

FreeBSD 用的 PS Multi Tools 就是 Linux 版程式。它會在 Linux 相容層中執行。

1. 下載適用於 Linux 的版本並解壓縮。
2. 用 `su` 切換為 root，或使用 `sudo` 或 `doas`，然後執行 `./Installers/FreeBSD_Installer.sh`。這個指令碼會啟用 Linux 相容層，並安裝所需的套件。您已有的套件不會變更。
3. 以一般使用者的身分啟動 `./PSMultiTools`，或使用應用程式選單中的項目。

如果需要日文、韓文或中文字，安裝 `noto-jp`、`noto-kr`、`noto-sc` 或 `noto-tc`。

如果 `pkg` 詢問較新的 FreeBSD 版本，回答 `n`，並先用 `freebsd-update` 更新系統。較新版本的套件可能無法在您的版本上啟動。

以下功能無法在 FreeBSD 上使用，因為 FreeBSD 的 Linux 相容層無法存取硬體，或缺少函式庫。相關頁面也會說明這一點：

- PSX 的硬碟
- PS3 的記憶卡轉接器。記憶卡映像檔可以正常使用
- PPPwn
- 簽署 PS5 程式
- 程式內的網頁和影片。網頁會在您的瀏覽器中開啟

## Android

1. 在裝置上開啟[發行頁面](https://github.com/SvenGDK/PS-Multi-Tools/releases)，下載名稱以 `android.apk` 結尾的檔案。
2. 開啟檔案。Android 會詢問是否允許瀏覽器安裝應用程式。選擇允許。
3. 啟動 **PS Multi Tools**。

您也可以用電腦上的 PS Multi Tools，透過連接線[安裝應用程式](Tools-for-all-consoles.md#手機和平板電腦應用程式)。沒有連接線時，它會顯示 QR 碼，掃描即可取代步驟 1。

工具第一次需要某項權限時，應用程式會要求授予權限：

| 權限 | 用途 |
| --- | --- |
| 鄰近裝置（從 Android 17 開始） | 所有會連線到網路中主機的功能 |
| 通知（從 Android 13 開始） | 使用其他應用程式時，顯示傳輸和下載的進度 |
| 檔案（僅限 Android 8 到 10） | 將檔案儲存到資料夾 `Download/PS Multi Tools` |
| 存取 USB 隨身碟（每個隨身碟分別授權） | USB 隨身碟寫入工具 |

[Android](Android.md) 說明這個應用程式，並列出它的工具。

## iPhone 和 iPad

這個應用程式沒有在 App Store 上架，它的檔案也沒有簽章。iOS 只會啟動已簽署的應用程式，因此要由您自己簽署：電腦上的程式會用您的 Apple 帳號簽署應用程式，然後安裝。這種方式稱為側載。免費的 Apple 帳號即可。

### 使用 PS Multi Tools 安裝

適用於 Windows、macOS 和 Linux 的 PS Multi Tools 可以直接簽署並安裝應用程式。您需要一條 USB 連接線。

1. 在 Windows 上，從 Microsoft Store 安裝免費的應用程式 [Apple 裝置 (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k)，並開啟一次。在 Linux 上，安裝套件 `usbmuxd`。在 Mac 上不需要安裝任何東西。
2. 啟動 PS Multi Tools，然後在首頁上按 **安裝應用程式**。
3. 用連接線連接裝置，並將它解鎖。裝置會出現在清單中。
4. 按 **安裝**。當裝置詢問是否信任這台電腦時，輕觸 **信任**，然後輸入裝置的密碼。
5. 輸入您的 Apple 帳號及其密碼。然後輸入驗證碼，Apple 會將它傳送到您的其他裝置，或透過簡訊傳送。
6. 繼續進行[首次啟動](#首次啟動)。安裝完成後，頁面也會顯示這些步驟。

程式會從 GitHub 下載最新版本，並檢查其 SHA-256 值。接著向 Apple 取得憑證、App ID 和描述檔，用它們簽署應用程式，再將應用程式複製到裝置。下次只需要按 **重新安裝**。

您的密碼只會由 Apple 驗證，程式絕不會儲存。如果您不想為此使用自己的帳號，可以另外建立一個帳號。它不必是裝置上使用的帳號。[手機和平板電腦應用程式](Tools-for-all-consoles.md#手機和平板電腦應用程式)說明了誰會取得哪些資料。

### 使用其他程式安裝

以下程式也可以安裝應用程式。AltStore 和 SideStore 不需要連接線就能續簽應用程式：

| 程式 | 電腦 | 如何讓應用程式保持有效 |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows、macOS | 應用程式必須每 7 天重新安裝一次。當裝置已連接或位於同一個 Wi-Fi 網路時，Sideloadly 可以為您完成這項工作 |
| [AltStore Classic](https://altstore.io) | Windows、macOS | 裝置上的 AltStore 會續簽應用程式。您的電腦必須開機，並位於同一個 Wi-Fi 網路 |
| [SideStore](https://sidestore.io) | Windows、macOS、Linux | 裝置上的 SideStore 會續簽應用程式。只有首次安裝時需要電腦 |
| [Xcode](https://developer.apple.com/xcode/) | macOS | 供開發者使用。它會從原始碼建置應用程式，詳見[建置](Building.md#ios-應用程式) |

這些程式屬於其他開發者，因此只應從連結的頁面下載。它們也會要求輸入您的 Apple 帳號及其密碼。

### 使用 Sideloadly 安裝

1. 在 Windows 上，從 Apple 的網頁安裝 iTunes 和 iCloud。Microsoft Store 的版本無法使用。Sideloadly 的下載頁面提供正確版本的連結。
2. 安裝 [Sideloadly](https://sideloadly.io) 並啟動它。
3. 在電腦上開啟[發行頁面](https://github.com/SvenGDK/PS-Multi-Tools/releases)，下載名稱以 `ios.ipa` 結尾的檔案。
4. 用連接線連接裝置，將裝置解鎖，然後輕觸 **信任**。
5. 將檔案拖放到 Sideloadly 的視窗，輸入您的 Apple 帳號，然後按 **Start**。輸入 Apple 傳送給您的驗證碼。
6. 繼續進行[首次啟動](#首次啟動)。

### 使用 AltStore 安裝

1. 在電腦上安裝 AltServer，並在裝置上安裝 AltStore。AltStore 說明了 [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) 和 [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos) 上的每個步驟。使用 AltStore Classic。AltStore PAL 只能安裝經 Apple 檢查過的應用程式。
2. 在裝置上開啟[發行頁面](https://github.com/SvenGDK/PS-Multi-Tools/releases)，下載名稱以 `ios.ipa` 結尾的檔案。
3. 開啟 AltStore，前往 **My Apps**，按 **+**，然後選擇檔案。AltServer 必須正在電腦上執行。
4. 繼續進行[首次啟動](#首次啟動)。

AltStore 需要 iOS 17.4 或更新版本。

### 使用 SideStore 安裝

1. 在電腦上用程式 iloader 安裝 SideStore。SideStore 說明了 Windows、macOS 和 Linux 上的[每個步驟](https://docs.sidestore.io/docs/installation/prerequisites)。
2. 在裝置上開啟[發行頁面](https://github.com/SvenGDK/PS-Multi-Tools/releases)，下載名稱以 `ios.ipa` 結尾的檔案。
3. 開啟在 SideStore 安裝過程中設定的 VPN。它只會連回您自己的裝置，不使用任何伺服器。
4. 開啟 SideStore，前往 **My Apps**，按 **+**，然後選擇檔案。
5. 繼續進行[首次啟動](#首次啟動)。

SideStore 仍是測試版。在 Linux 上，[iloader](https://iloader.app) 也可以直接安裝檔案。這樣就要每 7 天重複一次這個步驟。

### 首次啟動

1. 在裝置上前往 **設定 > 一般 > VPN 與裝置管理**，輕觸您的 Apple 帳號，然後輕觸 **信任**。從 iOS 18 開始，裝置會為此重新啟動：輕觸 **允許並重新啟動** 確認。
2. 前往 **設定 > 隱私權與安全性 > 開發者模式**，開啟這個模式，然後重新啟動裝置。重新啟動後，確認詢問並輸入裝置的密碼。iOS 會告知這會降低裝置的安全性。沒有開發者模式，iOS 就不會啟動任何側載的應用程式。
3. 啟動 **PS Multi Tools**。第一次連線到主機時，iOS 會詢問是否允許應用程式尋找區域網路上的裝置。選擇允許，否則無法連線到任何主機。

步驟 1 和 2 只需要做一次。AltStore 和 SideStore 在自己的安裝過程中就會要求這兩個步驟。

| 權限 | 用途 |
| --- | --- |
| 區域網路 | 所有會連線到主機的功能 |
| 通知 | 使用其他應用程式時，顯示有關工作的訊息 |
| 照片（僅加入） | 將主機的螢幕截圖和影片儲存到照片圖庫 |

### 續簽或更新應用程式

- 7 天後，iOS 不會再啟動應用程式，並顯示它已無法使用。用相同的程式和相同的 Apple 帳號重新安裝檔案。
- AltStore 和 SideStore 會在背景續簽應用程式。如果沒有成功，開啟它們並按 **Refresh All**。
- 有新版本時，應用程式會告訴您。在 **關於** 頁面按 **下載**，然後用與第一次相同的方式安裝新檔案。

續簽或更新之前，不要刪除應用程式。這樣就能保留您的設定和檔案。

### 免費 Apple 帳號的限制

[Apple 設定的這些限制](https://developer.apple.com/help/account/basics/about-your-developer-account)適用於所有側載的應用程式，並合併計算：

| 限制 | 說明 |
| --- | --- |
| 7 天 | 應用程式在 7 天內可以啟動。之後需要續簽 |
| 一台裝置 3 個應用程式 | AltStore 和 SideStore 也計算在內 |
| 7 天內 10 個 App ID | 每個側載的應用程式至少需要一個。PS Multi Tools 需要一個 |
| 7 天內 3 台裝置 | 最多可以在三台裝置上安裝應用程式 |

如果有 [Apple Developer Program](https://developer.apple.com/programs/) 的付費會員資格，應用程式最長可以執行一年。

[iPhone 和 iPad](iOS.md) 說明這個應用程式，並列出它的工具。

## 模擬器

發行頁面上也有適用於您系統的模擬器壓縮檔，例如 `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`。只有要在電腦上執行遊戲備份時才需要它。

| 系統 | 模擬器 | 做法 |
| --- | --- | --- |
| Windows | PCSX2、RPCS3、shadPS4、PPSSPP、Vita3K、ePSXe | 將壓縮檔解壓縮到 PS Multi Tools 的資料夾。之後資料夾 `Emulators` 會與 `PSMultiTools.exe` 放在一起 |
| Linux | PCSX2、RPCS3、shadPS4、PPSSPP、Vita3K | 將壓縮檔解壓縮到 PS Multi Tools 的資料夾。之後資料夾 `Emulators` 會與 `PSMultiTools` 放在一起 |
| macOS，Apple Silicon | RPCS3、PPSSPP、Vita3K | 將模擬器移到「應用程式」資料夾（`Applications`） |
| macOS，Intel | PCSX2、RPCS3、shadPS4、Vita3K | 將模擬器移到「應用程式」資料夾（`Applications`） |

如果要在 Linux 和 macOS 上執行 PS1 遊戲，自行安裝 [DuckStation](https://www.duckstation.org)。它的授權不允許他人轉散布。**模擬器** 頁面會顯示找到的模擬器，也會使用您自行安裝的模擬器。在 FreeBSD 上，用 `pkg` 安裝模擬器。

## 更新

程式啟動時會尋找新版本。可以在設定中關閉這項功能。

1. 開啟 **關於**，然後按 **檢查更新**。
2. 按 **安裝並重新啟動**。程式會下載套件、檢查其 SHA-256 值、取代自己的檔案，然後重新啟動。您的設定和 `Tools` 中您自己的檔案都會保留。

如果有檔案無法取代，舊版本會保持完整，並在重新啟動後告訴您原因。

版本 17 之前的版本會用自己的功能更新。它會下載版本 17，並在首次啟動時移除舊版本的約 300 個檔案。

有新版本時，Android 應用程式也會告訴您。在 **關於** 頁面按 **下載**，然後開啟下載的檔案。您的設定會保留。

有新版本時，iPhone 和 iPad 應用程式也會告訴您。您可以[直接安裝新版本來覆蓋舊版本](#續簽或更新應用程式)。

## 程式存放檔案的位置

| | Windows | Linux 和 FreeBSD | macOS |
| --- | --- | --- | --- |
| 設定和記錄 | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| 封面和暫存檔 | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

首次啟動時，會沿用版本 16 的設定（`psmt-config.ini`）。

在 iPhone 或 iPad 上安裝後，設定資料夾中還會有檔案 `apple.dat`。其中包含您的登入資訊和簽署用的金鑰，但不包含您的密碼。只有您自己的使用者可以讀取這個檔案。在 **手機和平板電腦應用程式** 頁面按 **登出**，即可移除登入資訊。

在 Android 上，設定、封面和暫存檔位於應用程式內部。工具建立的檔案位於 `Download/PS Multi Tools`。可以在設定中選擇其他資料夾。

在 iPhone 和 iPad 上，設定、封面和暫存檔也位於應用程式內部。工具建立的檔案位於「檔案」App 的 **我的 iPhone > PS Multi Tools** 或 **我的 iPad > PS Multi Tools**。可以在設定中選擇其他資料夾。

## 移除程式

刪除程式的資料夾，以及上方表格中的兩個資料夾。在 Linux 上，還要刪除 `~/.local/share/applications/ps-multi-tools.desktop`。
如果您用 PS Multi Tools 開啟 `.pkg` 檔案，先在設定中關閉這項功能。

在 Android 上，用與其他應用程式相同的方式解除安裝。`Download/PS Multi Tools` 中的檔案會保留。

在 iPhone 和 iPad 上，用與其他應用程式相同的方式刪除。iOS 也會刪除應用程式在「檔案」App 中的資料夾，因此先將要保留的檔案移到其他位置。
