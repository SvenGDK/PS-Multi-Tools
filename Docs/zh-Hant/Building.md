<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# 建置

## 需求

- [.NET 10 SDK](https://dotnet.microsoft.com/download) 或更新版本
- PowerShell 7.4 或更新版本，用於發行指令碼
- 含有工作負載「使用 C++ 的桌面開發」的 Visual Studio，僅用於 `PSMT-Update.exe`
- Android SDK，僅用於 Android 應用程式，由 [Android Studio](https://developer.android.com/studio) 安裝。建置時會下載所需的平台和建置工具，也會尋找或下載正確的 Java 版本
- 裝有 Xcode 26 或更新版本的 Mac，僅用於 iPhone 和 iPad 應用程式

## 專案

| 資料夾 | 內容 |
| --- | --- |
| `PSMultiTools` | 程式本身：視窗、主題、頁面 |
| `PSMultiTools.Core` | 檔案格式、主機連線、遊戲庫掃描器、下載、設定。這個部分不依賴使用者介面 |
| `PSMultiTools.Updater` | `PSMT-Update.exe`，用於在 Windows 上更新版本 17 之前的版本 |
| `PSMultiTools.Android` | Android 應用程式，詳見 [Android 應用程式](#android-應用程式) |
| `PSMultiTools.iOS` | iPhone 和 iPad 應用程式，詳見 [iOS 應用程式](#ios-應用程式) |
| `Libraries/Managed` | LibOrbisPkg 和 LibProsperoPkg，由公開的原始碼建置 |
| `Tools`, `Libraries`, `Drivers` | 外部程式及其函式庫和驅動程式，每個系統各有一個資料夾。`Tools/Common` 供所有系統使用 |
| `Translations` | 所有語言的程式文字和指南文字，詳見[翻譯](Translations.md) |
| `www` | 網站 [psmulti.tools](https://psmulti.tools)，詳見 `www/README.md` |
| `Build` | 發行指令碼，以及 macOS 和 Linux 用的檔案 |
| `Build/MacSignature` | 簽署 macOS 版程式。它不需要 Mac |
| `Build/Translations` | 將程式、應用程式和指南的文字寫入供譯者使用的檔案，檢查這些檔案，並產生翻譯後的指南 |
| `Build/Website` | 將工具的名稱和說明寫入網站 |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | 打包隨版本發行的模擬器 |
| `Build/macOS/Tools` | macOS 版 `fwpkg`、`pkg2zip` 和 `rcomage` 的指令碼和變更 |
| `Installers` | 在 Linux 和 FreeBSD 上安裝所需套件的指令碼 |
| `.github/workflows` | 發布網站，並向已安裝的程式提供新版本，詳見[發布版本](#發布版本) |

每款主機在 `PSMultiTools/Features` 中都有自己的資料夾。其中的模組類別會註冊遊戲庫、工具及其頁面。
所有顏色都來自 `PSMultiTools/Theme/Palettes.axaml`。

## 建置和啟動

```
dotnet build
dotnet run --project PSMultiTools
```

建置時會將適用於您系統的外部程式複製到輸出資料夾。`-p:CopyTools=false` 可略過這個步驟。

## Android 應用程式

應用程式使用 Kotlin 和 Jetpack Compose。在 Android Studio 中開啟資料夾 `PSMultiTools.Android`，或在命令列建置，並在已連接的裝置上啟動：

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| 資料夾 | 內容 |
| --- | --- |
| `core` | 檔案格式、主機連線、下載和工具的設定。這個部分不依賴 Android，因此測試可在電腦上執行 |
| `app` | 頁面、儲存空間、通知，以及其他所有需要 Android 的部分 |
| `buildSrc` | 從桌面版的檔案取得文字、圖示、顏色、圖片、授權和下載清單 |

應用程式和桌面版共用這些檔案。新的翻譯、圖示或下載項目只需加入一次。應用程式的版本號碼也取自 `Directory.Build.props`。

| 指令 | 作用 |
| --- | --- |
| `./gradlew :core:test` | 執行檔案格式和連線的測試 |
| `./gradlew :app:connectedDebugAndroidTest` | 在已連接的裝置上執行儲存空間、資料庫、圖片和頁面的測試。之後 Gradle 會從裝置移除偵錯版本 |
| `./gradlew :app:lintRelease` | 檢查應用程式是否有錯誤 |
| `./gradlew :app:assembleRelease -PtestSigning` | 使用測試金鑰建置發行版本，供您自己的裝置使用 |

偵錯版本的名稱是 `com.psmultitools.debug`，因此可以與發行版本 `com.psmultitools` 同時安裝在一台裝置上。

### 簽署金鑰

只有當更新的簽章與已安裝版本相同時，Android 才會安裝更新。為所有版本建立同一個金鑰，並將副本保存在安全的地方。沒有這個金鑰，就無法再更新應用程式。

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

將檔案放入 `PSMultiTools.Android`，並在同一個資料夾中建立 `keystore.properties`。git 會忽略這兩個檔案：

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## iOS 應用程式

iPhone 和 iPad 應用程式使用 Swift 和 SwiftUI，不使用其他開發者的套件。在 Xcode 中開啟 `PSMultiTools.iOS/PSMultiTools.xcodeproj`，在 scheme `PSMultiTools` 旁選擇模擬器，然後按 **Run**。

在您自己的裝置上，應用程式需要您的簽章。免費的 Apple 帳號即可：

1. 在 Xcode 的設定中登入您的 Apple 帳號。
2. 選取專案，再選取 target `PSMultiTools` 和 **Signing & Capabilities**。選擇您的團隊，並輸入自己的 Bundle Identifier，例如 `com.example.psmultitools`。
3. 連接裝置，在 scheme 旁選擇它，然後按 **Run**。
4. 在裝置上信任您的帳號，並開啟開發者模式，詳見[首次啟動](Installation.md#首次啟動)。

| 資料夾 | 內容 |
| --- | --- |
| `Core` | 檔案格式、主機連線、遊戲庫和下載。這個部分不依賴使用者介面，因此 `CoreTests` 中的測試可在 Mac 上執行 |
| `App` | 頁面、設定、儲存空間、背景工作，以及其他所有需要 iOS 的部分 |
| `UITests` | 像使用者一樣操作應用程式的測試 |
| `Scripts` | `prepare.sh` 會從桌面版的檔案取得文字、圖示、顏色、圖片、授權和資料。Xcode 在每次建置前都會執行它 |

應用程式與桌面版和 Android 應用程式共用這些檔案。它的版本號碼也取自 `Directory.Build.props`。

| 指令 | 作用 |
| --- | --- |
| `swift test`（在 `PSMultiTools.iOS` 中執行） | 在 Mac 上執行檔案格式和連線的測試。只有這個指令需要 `Package.swift` |
| Xcode 中的 **Product > Test** | 在所選的模擬器或裝置上執行 UI 測試。使用的 scheme 是 `PSMultiTools` |
| `./Build/iOS.sh` | 執行 `Core` 的測試，並建立發行檔案 `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

發行檔案沒有簽章。使用者在[安裝](Installation.md#iphone-和-ipad)時用自己的 Apple 帳號簽署。

| `Build/iOS.sh` 的選項 | 作用 |
| --- | --- |
| `--lists <folder>` | 將這個資料夾中的 `ps1ids.txt`、`ps2ids.txt` 和 `dkeydb.html` 加入應用程式 |
| `--output <folder>` | 將發行檔案寫入其他資料夾 |
| `--no-tests` | 不執行測試 |

## 發行

```
./Build/Publish.ps1
```

指令碼會在資料夾 `artifacts` 中建立：

- 每個系統各一個資料夾，內含可直接啟動的程式
- `packages`，內含更新套件、應用程式 `AndroidUpdate.apk` 和 `iOSUpdate.ipa`、記載其 SHA-256 值的 `LatestBuild.json`，以及 `PSMT-Update.exe`

指令碼會先檢查翻譯，如果有缺漏就會停止。Android 應用程式需要[簽署金鑰](#簽署金鑰)。只有 Mac 能建置 iOS 應用程式：在 Mac 上執行 `./Build/iOS.sh`，再用 `-IosPackage` 指定產生的檔案。

macOS 版程式會加上不含憑證的簽章。簽章涵蓋所有檔案，因此 macOS 會詢問使用者，而不會顯示程式已損毀。為此，`Contents/MacOS` 中只能有程式。其他所有內容都位於 `Contents/Resources`，並透過連結保留在平常的位置。如果有 Apple 的開發者憑證，可以重新簽署 `PSMultiTools.app` 並交由 Apple 檢查。這樣就完全不會出現詢問。

| 選項 | 作用 |
| --- | --- |
| `-Targets win-x64` | 只建置指定的系統。`android` 和 `ios` 是應用程式 |
| `-IosPackage <file>` | `Build/iOS.sh` 在 Mac 上產生的 `.ipa` 檔案。在 Mac 上執行指令碼時，它會自行建置應用程式 |
| `-DataFolder <folder>` | 加入不屬於存放庫的檔案，並在 `artifacts/release` 中建立完整版本（macOS 版為 `PSMultiTools.app`）。應用程式是同一個資料夾中的 `PS-Multi-Tools-<version>-android.apk` 和 `PS-Multi-Tools-<version>-ios.ipa` |
| `-PackageAddress <address>` | 網際網路上的資料夾，已安裝的程式會從這裡下載套件。沒有這個選項時，套件來自存放庫。詳見[發布版本](#發布版本) |
| `-UpdateRepository` | 將套件複製到存放庫的根目錄，用於不在 GitHub 發行版本中的版本 |
| `-Notes "..."` | 關於這個版本的簡短說明 |

版本號碼位於 `Directory.Build.props`。

### 發布版本

版本 17.1.0 及更新版本的套件位於 GitHub 發行版本中，而不在存放庫中，因為每個版本會有超過 400 MB 的資料永久留在存放庫的歷史記錄中。

1. 在 `Directory.Build.props` 中設定版本號碼，然後執行 `dotnet run --project Build/Website`。
2. 在 Mac 上執行 `./Build/iOS.sh --lists <folder>`。
3. 執行發行指令碼，並指定新發行版本的網址：

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. 在 GitHub 上建立發行版本，存為 **草稿**，標籤為 `v17.1.0`。上傳 `artifacts/release` 和 `artifacts/packages` 中的檔案。`FreeBSDUpdate.zip`、`LatestBuild.txt` 和 `PSMT-Update.exe` 僅供版本 17 之前的版本使用，不屬於這個發行版本。
5. 所有檔案都上傳後，發布這個發行版本。

發布後，更新就會上線。已安裝的程式會查看分支 `main` 上的 `LatestBuild.json`。工作流程 **Update** 會從已發布的發行版本取得這個檔案，檢查所有套件是否齊全且大小正確，再將它寫入 `main`。從這時起，每個版本 17 都會提供新版本。草稿或預先發行版本不會造成任何變更。工作流程 **Website** 也會啟動，因此下載頁面會顯示新檔案。

版本 17 之前的版本會從存放庫下載 `PSMT-Update.exe` 或 `PSMTUpdate.sh`。兩者都會安裝 `LatestBuild.json` 中註明的版本。這兩個檔案的舊複本則使用存放庫中的套件。這些套件維持在 17.0.0，再由這個版本找到最新版本。

### 完整版本所需的檔案

有些功能需要不屬於存放庫的檔案，因為這些檔案屬於其他開發者，或是非常大。將它們放入一個存放資料的資料夾，啟動指令碼時用 `-DataFolder` 指定這個資料夾。子資料夾 `Common` 供所有系統使用，`Windows`、`Linux` 和 `macOS` 則各供一個系統使用。檔案在其中的位置與在 `Tools` 中相同：

| 檔案或資料夾 | 功能 |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | PS1 和 PS2 遊戲的標題 |
| `libcrypt.txt` | 歐洲版 PS1 遊戲的 PS Classics 套件 |
| `dkeydb.html` | PS3 映像檔的光碟金鑰、Redump 資料庫中的名稱 |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | KELF 封裝工具、PSX 的專案 |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | PSX 的專案 |
| `PS2/FMCB` | 將 FreeMcBoot 安裝到記憶卡 |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | PS Classics 套件 |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | 主機資訊與快速操作 |
| `NPXS40169`, `NPXS20102` | 網頁瀏覽器安裝工具 |

缺少檔案只會影響對應的功能。頁面會指出檔案和資料夾。

應用程式從子資料夾 `Common` 取得 `ps1ids.txt`、`ps2ids.txt` 和 `dkeydb.html`。對於 iOS 應用程式，用 `Build/iOS.sh` 的選項 `--lists` 指定這個子資料夾。如果應用程式沒有附上這些檔案，使用者可以在設定中加入自己的檔案。

### 模擬器

模擬器不包含在程式中。以下指令碼會從各專案的頁面下載最新的模擬器、加以檢查，並在 `artifacts/release` 中為每個系統建立一個壓縮檔：

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

第一個指令碼建立 Windows 和 Linux 的壓縮檔，第二個建立 macOS 的壓縮檔，而且需要 Mac。將這些壓縮檔隨發行版本一起上傳。如果名稱包含 `Emulators`，而且結尾與程式的檔案相同（例如 `Emulators-win-x64.zip`），網站就會提供這些壓縮檔。

## 下載伺服器的網址

有些較舊的檔案沒有官方頁面。程式會從作者的伺服器下載這些檔案。伺服器的網址不包含在原始碼中。程式和應用程式的發行版本在建置時，會從 `PSMultiTools.Core/Data/mirror.txt` 讀取網址。這個檔案只有一行，而且 git 會忽略它。沒有這個檔案時，程式和應用程式仍可正常運作，您也可以在設定中輸入網址。
