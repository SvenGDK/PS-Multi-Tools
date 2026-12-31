<!-- This guide comes from Translations/Guides/zh-Hant.po. Change its texts there, see Docs/Translations.md. -->

# 連線到主機

電腦和主機必須使用同一個網路。在 **設定 > 主機位址** 中輸入一次主機的 IP 位址，所有工具都會使用它。

可以在主機上查看位址：

| 主機 | 選單 |
| --- | --- |
| PS3 | 「設定」>「網路設定」>「設定內容與連線狀態一覽」 |
| PS4 | 「設定」>「網路」>「查看連線狀態」 |
| PS5 | 「設定」>「網路」>「連線狀態」>「查看連線狀態」 |

在路由器中為主機設定固定位址，否則位址可能會在重新啟動後改變。

[尋找主機](Tools-for-all-consoles.md#尋找主機)會搜尋網路，並為您填入位址。

## 主機上的服務

只有當主機上有服務正在執行時，主機才會回應。這些服務屬於自製韌體或 payload。

### PS3

| 服務 | 連接埠 | 提供者 |
| --- | --- | --- |
| FTP | 21 | webMAN MOD、multiMAN、IRISMAN |
| 網頁介面 | 80 | webMAN MOD |

### PS4

| 服務 | 連接埠 | 提供者 |
| --- | --- | --- |
| Payload 接收程式 | 9090 | GoldHEN (BinLoader Server)。它在每次接收 payload 後就會結束，必須重新開啟 |
| Payload 接收程式 | 9020, 9021 | 漏洞網站、ELF 載入器 |
| FTP | 2121 | GoldHEN |
| 套件安裝程式 | 12800 | Remote Package Installer |

### PS5

| 服務 | 連接埠 | 提供者 |
| --- | --- | --- |
| ELF 載入器 | 9020, 9021 | 漏洞程式、elfldr |
| FTP | 1337 | etaHEN、FTPS5 |
| FTP | 2121 | ftpsrv |
| 核心記錄 | 3232, 9081 | klogsrv、etaHEN |
| 套件安裝程式 | 9090, 12800 | etaHEN |
| 套件安裝程式 | 12800 | pkg-sender 接收程式 |
| 套件安裝程式 | 9040 | ezRemote |
| 網頁介面 | 8080 | websrv |
| Shell | 2323 | shsrv |
| Payload 管理員 | 8084 | Payload Manager |

PS5 頁面上的工具 **連接埠檢查** 會顯示其中哪些服務會回應。

## 在 PS5 上的順序

1. 啟動適用於您韌體的漏洞程式。**指南** 分頁提供相關連結。
2. 如果漏洞程式沒有啟動 ELF 載入器，傳送 ELF 載入器或 etaHEN。
3. 使用需要 FTP 的工具之前，先傳送 `ftpsrv` 或 etaHEN。
4. 在 PS Multi Tools 中開啟工具。

Payload 位於 **下載** 分頁，可用 **Payload 傳送工具** 傳送。

## 電腦上的服務

有些功能的方向相反，由主機連線到電腦：

| 功能 | 電腦上的連接埠 |
| --- | --- |
| PS3 網路伺服器（ps3netsrv） | 38008 |
| PKG 傳送工具 | 19397，透過 GoldHEN 時還會使用 19398。第一個連接埠可在工具的頁面上變更 |

防火牆必須允許這些連線。服務第一次啟動時，Windows 會詢問，這時選擇私人網路。在 Linux 上允許這個連接埠，例如使用 `sudo ufw allow 38008/tcp`。

## 主機沒有回應

1. 檢查服務是否正在執行。主機重新啟動後，必須再次啟動服務。
2. 檢查主機上的 IP 位址。位址可能已經改變。
3. 對於 PS5，開啟 **連接埠檢查**；對於 PS3，開啟 webMAN MOD 的網頁介面。
4. 待命模式會關閉網路服務。
5. 在 macOS 上，於「系統設定」>「隱私權與安全性」>「區域網路」中允許 PS Multi Tools。在 iPhone 和 iPad 上，於「設定」>「隱私權與安全性」>「區域網路」中允許。
6. 電腦、手機或平板電腦上的 VPN 可能會讓家用網路無法存取。關閉 VPN 試試。
