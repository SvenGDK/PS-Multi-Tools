<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Kurulum

PS Multi Tools; Windows, Linux, macOS ve FreeBSD'de çalışır. Android, iPhone ve iPad için uygulaması da vardır. .NET çalışma zamanı programla birlikte gelir, ayrıca kurmanız gerekmez.

| Sistem | Gereksinim |
| --- | --- |
| Windows | Windows 10 veya 11, 64 bit |
| Linux | Masaüstü ortamı olan 64 bit bilgisayar (x86-64), 2019 veya sonrasında çıkmış bir dağıtım (glibc 2.28) |
| macOS | macOS 14 veya sonrası, Apple Silicon veya Intel |
| FreeBSD | FreeBSD 14 veya sonrası, Linux uyumluluk katmanıyla |
| Android | Android 8 veya sonrası yüklü telefon, katlanabilir cihaz veya tablet |
| iPhone ve iPad | iOS 17, iPadOS 17 veya sonrası, bir Apple Hesabı ve ilk kurulum için bir bilgisayar |

## Windows

1. Windows için en yeni sürümü [sürümler sayfasından](https://github.com/SvenGDK/PS-Multi-Tools/releases) indirin.
2. Arşivi, yazma izninizin olduğu bir klasöre ayıklayın, örneğin `C:\PS Multi Tools`. `C:\Program Files` klasörünü kullanmayın, çünkü güncellemeler yazma izni gerektirir.
3. `PSMultiTools.exe` dosyasını başlatın.

Bazı araçlar için bir aygıt sürücüsü gerekir. Eksikse aracın sayfası bunu size bildirir:

| Aygıt sürücüsü | Ne için gerekli |
| --- | --- |
| Hafıza kartı adaptörü (**Hafıza kartları** sayfası kurar) | Gerçek PS2 hafıza kartları |
| [Npcap](https://npcap.com/#download) | PPPwn |
| NBD aygıt sürücüsü (PSX'in **Projeler** sayfası kurar) | Ağ üzerinden PSX sabit diski |
| [Dokan](https://github.com/dokan-dev/dokany/releases) | Bir PSX bölümünü sürücü olarak gösterme |

Birkaç harici program için Microsoft'un bir C++ çalışma zamanı gerekir. Bilgisayarların çoğunda ilki zaten kuruludur:

| Çalışma zamanı | Ne için gerekli |
| --- | --- |
| [Visual C++ 2015-2022 x64](https://aka.ms/vs/17/release/vc_redist.x64.exe) | Ağ üzerinden PSX sabit diski |
| [Visual C++ 2012 x64](https://www.microsoft.com/en-us/download/details.aspx?id=30679) | PS Vita içeriğinin şifresini çözme |

## Linux

1. Linux için en yeni sürümü indirin ve ayıklayın, örneğin `~/PS Multi Tools` klasörüne.
2. Dağıtımınıza uygun kurulum betiğini bir kez çalıştırın. Betik, programın ihtiyaç duyduğu paketleri kurar ve programı uygulama menüsüne ekler:

| Dağıtım | Betik |
| --- | --- |
| Debian, Ubuntu, Linux Mint | `sudo ./Installers/UbuntuDebianMint_Installer.sh` |
| Fedora | `sudo ./Installers/Fedora_Installer.sh` |
| Arch Linux, Manjaro, CachyOS | `sudo ./Installers/Arch_Installer.sh` |

3. `./PSMultiTools` programını başlatın veya uygulama menüsündeki girişi kullanın.

Betiklerin iki seçeneği vardır. `--minimal` yalnızca programın başlaması için gerekenleri kurar. `--dry-run` komutları gösterir ve hiçbir şeyi değiştirmez.
Sisteminizde `sudo` yoksa `su` ile root olun ve betiği çalıştırın. Program yine de klasörünün sahibi olan kullanıcıya ait kalır.

Paketleri kendiniz kurmak isterseniz gruplar şunlardır:

| Amaç | Debian ve Ubuntu | Fedora | Arch |
| --- | --- | --- | --- |
| Programın başlaması | libicu, libx11-6, libice6, libsm6, libxext6, libxrandr2, libxi6, libxcursor1, libfontconfig1, libgl1 | libicu, libX11, libICE, libSM, libXext, libXrandr, libXi, libXcursor, fontconfig, mesa-libGL | icu, libx11, libice, libsm, libxext, libxrandr, libxi, libxcursor, fontconfig, libglvnd |
| Ses ve video | libvlc5, vlc-plugin-base | vlc-libs, vlc-plugins-base, vlc-plugin-ffmpeg | vlc |
| Programın içindeki web sayfaları | libwebkit2gtk-4.1-0 | webkit2gtk4.1 | webkit2gtk-4.1 |
| Diske yazma | xorriso | xorriso | libisoburn |
| PS3 hafıza kartı adaptörü | libusb-0.1-4, libusb-1.0-0 | libusb-compat-0.1, libusb1 | libusb-compat, libusb |
| PS Vita içeriğinin şifresini çözme | libcurl4 | libcurl | curl |
| PSX'in sürücüsü | libfuse2, nbd-client, pkexec | fuse-libs, nbd, polkit | fuse2, nbd, polkit |
| Disk görüntülerini sürücü olarak bağlama | udisks2 | udisks2 | udisks2 |
| Sürümle gelen arşivdeki emülatörler | fuse3, libopengl0 | fuse3, libglvnd-opengl | fuse3 |
| Japonca, Korece ve Çince karakterler | fonts-noto-cjk | google-noto-sans-cjk-fonts | noto-fonts-cjk |
| Windows programları | wine, winetricks | wine, winetricks | wine, wine-gecko, wine-mono, winetricks |

İlk satır dışındaki her şey isteğe bağlıdır. Bir paket yoksa yalnızca belirtilen işlev eksik olur.

Programın kendisi, 2019'dan itibaren çıkan dağıtımlarda başlar. İki harici program için daha yeni bir dağıtım gerekir:

| İşlev | En eski dağıtımlar |
| --- | --- |
| PSX'in sürücüsüne oyun kurma | Debian 12, Ubuntu 22.04, Fedora 35 |
| PS5 programlarını imzalama | Debian 13, Ubuntu 24.04, Fedora 39 |

`at9tool` gibi Windows programlarını Wine ile kullanıyorsanız `./Installers/WineVCRuntimes.sh` betiğini sudo olmadan bir kez çalıştırın. Betik, bu programların ihtiyaç duyduğu C++ çalışma zamanlarını kurar.

## macOS

1. Mac'inize uygun sürümü indirin: Apple Silicon için `osx-arm64`, Intel için `osx-x64`.
2. Arşivi ayıklayın ve `PSMultiTools.app` dosyasını `Applications` (Uygulamalar) klasörüne taşıyın. Güncellemeler ve kendi dosyalarınız yalnızca orada çalışır.
3. Programı başlatın. Programın ücretli bir Apple sertifikası yok, bu yüzden macOS programı doğrulayamadığını bildirir. **Bitti** düğmesine basın.
4. **Sistem Ayarları > Gizlilik ve Güvenlik** bölümünü açın, aşağı kaydırın ve **Yine de Aç** düğmesine basın. Bu yalnızca bir kez gerekir.
5. macOS, programın yerel ağdaki cihazları bulup bulamayacağını sorar. İzin verin, yoksa hiçbir konsola ulaşılamaz.

3. ve 4. adımlar yerine, indirme işaretini terminalde kaldırabilirsiniz:

```
xattr -dr com.apple.quarantine /Applications/PSMultiTools.app
```

Bazı işlevler [Homebrew](https://brew.sh) paketlerini kullanır:

| Homebrew paketi | Ne için gerekli |
| --- | --- |
| `brew install libusb libusb-compat` | PS3 hafıza kartı adaptörü |
| `brew install openssl@3` | PSP programlarının şifresini çözme |
| `brew install --cask macfuse` | Bir PSX bölümünü klasör olarak gösterme |
| `brew install --cask wine-stable` | `at9tool` gibi Windows programları |

Birlikte gelen tüm programlar Apple ve Intel işlemcilerde çalışır. Wine ve bazı emülatörler, Apple işlemcilerde Rosetta gerektirir. Rosetta'yı `softwareupdate --install-rosetta` ile kurabilirsiniz.

## FreeBSD

FreeBSD için PS Multi Tools, Linux programının kendisidir. Linux uyumluluk katmanında çalışır.

1. Linux sürümünü indirin ve ayıklayın.
2. `su` ile root olun veya `sudo` ya da `doas` kullanın ve `./Installers/FreeBSD_Installer.sh` betiğini çalıştırın. Betik, Linux uyumluluk katmanını etkinleştirir ve gereken paketleri kurar. Zaten kurulu olan paketler değiştirilmez.
3. `./PSMultiTools` programını normal kullanıcınızla başlatın veya uygulama menüsündeki girişi kullanın.

Japonca, Korece veya Çince karakterler için `noto-jp`, `noto-kr`, `noto-sc` veya `noto-tc` paketini kurun.

`pkg` daha yeni bir FreeBSD sürümü hakkında soru sorarsa `n` yanıtını verin ve önce sistemi `freebsd-update` ile güncelleyin. Yeni sürümün paketleri sizin sürümünüzde başlamayabilir.

Şu işlevler FreeBSD'de çalışmaz, çünkü sistemin Linux katmanının donanıma erişimi yoktur veya bir kütüphanesi eksiktir. İlgili sayfalar bunu belirtir:

- PSX'in sürücüsü
- PS3 hafıza kartı adaptörü. Hafıza kartı görüntü dosyaları çalışır
- PPPwn
- PS5 programlarını imzalama
- Programın içindeki web sayfaları ve videolar. Web sayfaları tarayıcınızda açılır

## Android

1. Cihazınızda [sürümler sayfasını](https://github.com/SvenGDK/PS-Multi-Tools/releases) açın ve adı `android.apk` ile biten dosyayı indirin.
2. Dosyayı açın. Android, tarayıcınızın uygulama yükleyip yükleyemeyeceğini sorar. İzin verin.
3. **PS Multi Tools** uygulamasını başlatın.

Bilgisayarınızdaki PS Multi Tools da kabloyla [uygulamayı kurabilir](Tools-for-all-consoles.md#telefon-ve-tablet-uygulaması). Kablo yoksa 1. adımın yerine tarayabileceğiniz bir QR kodu gösterir.

Uygulama, bir araç ilk kez ihtiyaç duyduğunda izin ister:

| İzin | Ne için gerekli |
| --- | --- |
| Yakındaki cihazlar, Android 17'den itibaren | Ağınızdaki bir konsola bağlanan her şey |
| Bildirimler, Android 13'ten itibaren | Siz başka bir uygulama kullanırken aktarımların ve indirmelerin ilerlemesi |
| Dosyalar, yalnızca Android 8 ila 10 | Dosyaları `Download/PS Multi Tools` klasörüne kaydetme |
| USB sürücüsüne erişim, her sürücü için ayrı | USB sürücüsüne yazma aracı |

[Android](Android.md) sayfası uygulamayı anlatır ve araçlarını listeler.

## iPhone ve iPad

Uygulama App Store'da yok ve dosyası imzalı değil. iOS yalnızca imzalı uygulamaları başlatır, bu yüzden uygulamayı kendiniz imzalarsınız: Bilgisayarınızdaki bir program bunu Apple Hesabınızla yapar ve uygulamayı kurar. Buna sideloading (yandan yükleme) denir. Ücretsiz bir Apple Hesabı yeterlidir.

### PS Multi Tools ile kurulum

Windows, macOS ve Linux için PS Multi Tools, uygulamayı kendisi imzalar ve kurar. Bunun için bir USB kablosu gerekir.

1. Windows'ta ücretsiz [Apple Aygıtları (Apple Devices)](https://apps.microsoft.com/detail/9np83lwlpz9k) uygulamasını Microsoft Store'dan kurun ve bir kez açın. Linux'ta `usbmuxd` paketini kurun. Mac'te hiçbir şey gerekmez.
2. PS Multi Tools'u başlatın ve ana sayfada **Uygulamayı kur** düğmesine basın.
3. Cihazı kabloyla bağlayın ve kilidini açın. Cihaz listede görünür.
4. **Kur** düğmesine basın. Cihaz, bilgisayara güvenilip güvenilmeyeceğini sorduğunda **Güven** düğmesine dokunun ve cihazın parolasını girin.
5. Apple Hesabınızı ve parolasını girin. Ardından Apple'ın diğer cihazlarınıza veya SMS ile gönderdiği kodu girin.
6. [İlk başlatma](#i̇lk-başlatma) bölümüyle devam edin. Kurulumdan sonra bu adımları aracın sayfasında da görürsünüz.

Program, en yeni sürümü GitHub'dan indirir ve SHA-256 değerini kontrol eder. Apple'dan bir sertifika, bir uygulama kimliği ve bir profil alır, uygulamayı bunlarla imzalar ve cihaza kopyalar. Bir dahaki sefere yalnızca **Yeniden kur** düğmesine basarsınız.

Parolanız yalnızca Apple tarafından kontrol edilir, program onu hiçbir zaman kaydetmez. Bunun için kendi hesabınızı kullanmak istemiyorsanız ikinci bir hesap oluşturun. Girdiğiniz hesabın cihazda kullandığınız hesapla aynı olması gerekmez. Kimin hangi verileri aldığını [Telefon ve tablet uygulaması](Tools-for-all-consoles.md#telefon-ve-tablet-uygulaması) bölümünde görebilirsiniz.

### Başka bir programla kurulum

Bu programlar da uygulamayı kurar. AltStore ve SideStore, uygulamayı kablo olmadan yenileyebilir:

| Program | Bilgisayar | Uygulama nasıl geçerli kalır |
| --- | --- | --- |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | Uygulamayı 7 günde bir yeniden kurarsınız. Cihaz bağlıysa veya aynı Wi-Fi ağındaysa Sideloadly bunu sizin için yapabilir |
| [AltStore Classic](https://altstore.io) | Windows, macOS | Cihazdaki AltStore uygulamayı yeniler. Bilgisayarınız açık ve aynı Wi-Fi ağında olmalıdır |
| [SideStore](https://sidestore.io) | Windows, macOS, Linux | Cihazdaki SideStore uygulamayı yeniler. Bilgisayar yalnızca ilk kurulumda gerekir |
| [Xcode](https://developer.apple.com/xcode/) | macOS | Geliştiriciler için. Uygulamayı kaynak koddan derler, bkz. [Derleme](Building.md#ios-uygulaması) |

Bunlar başka geliştiricilerin programlarıdır, bu yüzden onları yalnızca bağlantısı verilen sayfalardan indirin. Bu programlar da Apple Hesabınızı ve parolasını ister.

### Sideloadly ile kurulum

1. Windows'ta iTunes ve iCloud'u Apple'ın web sayfasından kurun. Microsoft Store'daki sürümler çalışmaz. Doğru sürümlerin bağlantıları Sideloadly'nin indirme sayfasındadır.
2. [Sideloadly](https://sideloadly.io) programını kurun ve başlatın.
3. Bilgisayarda [sürümler sayfasını](https://github.com/SvenGDK/PS-Multi-Tools/releases) açın ve adı `ios.ipa` ile biten dosyayı indirin.
4. Cihazı kabloyla bağlayın, kilidini açın ve **Güven** düğmesine dokunun.
5. Dosyayı Sideloadly penceresine sürükleyin, Apple Hesabınızı girin ve **Start** düğmesine basın. Apple'ın size gönderdiği kodu girin.
6. [İlk başlatma](#i̇lk-başlatma) bölümüyle devam edin.

### AltStore ile kurulum

1. Bilgisayara AltServer'ı, cihaza AltStore'u kurun. AltStore, [Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows) ve [macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos) için tüm adımları gösterir. AltStore Classic'i kullanın. AltStore PAL yalnızca Apple'ın kontrol ettiği uygulamaları kurar.
2. Cihazda [sürümler sayfasını](https://github.com/SvenGDK/PS-Multi-Tools/releases) açın ve adı `ios.ipa` ile biten dosyayı indirin.
3. AltStore'u açın, **My Apps** bölümüne gidin, **+** düğmesine basın ve dosyayı seçin. Bilgisayarda AltServer çalışıyor olmalıdır.
4. [İlk başlatma](#i̇lk-başlatma) bölümüyle devam edin.

AltStore için iOS 17.4 veya sonrası gerekir.

### SideStore ile kurulum

1. SideStore'u bilgisayardaki iloader programıyla kurun. SideStore; Windows, macOS ve Linux için [tüm adımları](https://docs.sidestore.io/docs/installation/prerequisites) gösterir.
2. Cihazda [sürümler sayfasını](https://github.com/SvenGDK/PS-Multi-Tools/releases) açın ve adı `ios.ipa` ile biten dosyayı indirin.
3. SideStore kurulumundaki VPN'i açın. Bu VPN yalnızca kendi cihazınıza geri bağlanır ve sunucu kullanmaz.
4. SideStore'u açın, **My Apps** bölümüne gidin, **+** düğmesine basın ve dosyayı seçin.
5. [İlk başlatma](#i̇lk-başlatma) bölümüyle devam edin.

SideStore hâlâ bir beta sürümüdür. Linux'ta [iloader](https://iloader.app) dosyayı doğrudan da kurabilir. Bu durumda işlemi 7 günde bir tekrarlarsınız.

### İlk başlatma

1. Cihazda **Ayarlar > Genel > VPN ve Aygıt Yönetimi** bölümünü açın, Apple Hesabınıza ve ardından **Güven** düğmesine dokunun. iOS 18'den itibaren cihaz bunun için yeniden başlar: **İzin Ver ve Yeniden Başlat** ile onaylayın.
2. **Ayarlar > Gizlilik ve Güvenlik > Geliştirici Modu** bölümünü açın, modu etkinleştirin ve cihazı yeniden başlatın. Yeniden başlattıktan sonra soruyu onaylayın ve parolanızı girin. iOS, bunun cihazın güvenliğini azalttığını bildirir. Geliştirici Modu kapalıyken iOS, yandan yüklenen hiçbir uygulamayı başlatmaz.
3. **PS Multi Tools** uygulamasını başlatın. Bir konsola ilk kez bağlandığınızda iOS, uygulamanın yerel ağınızdaki cihazları bulup bulamayacağını sorar. İzin verin, yoksa hiçbir konsola ulaşılamaz.

1. ve 2. adımlar yalnızca bir kez gerekir. AltStore ve SideStore, bu adımları kendi kurulumları sırasında ister.

| İzin | Ne için gerekli |
| --- | --- |
| Yerel ağ | Bir konsola bağlanan her şey |
| Bildirimler | Siz başka bir uygulama kullanırken işlemlerinizle ilgili mesajlar |
| Fotoğraflar, yalnızca ekleme | Bir konsolun ekran görüntülerini ve videolarını fotoğraf arşivinize kaydetme |

### Uygulamayı yenileme veya güncelleme

- 7 gün sonra iOS uygulamayı başlatmaz ve uygulamanın artık kullanılamadığını bildirir. Dosyayı aynı programla ve aynı Apple Hesabıyla yeniden kurun.
- AltStore ve SideStore, uygulamayı arka planda yeniler. Bu işe yaramadıysa ilgili programı açın ve **Refresh All** düğmesine basın.
- Uygulama yeni sürümleri size bildirir. **Hakkında** sayfasında **İndir** düğmesine basın ve yeni dosyayı ilki gibi kurun.

Yenilemeden veya güncellemeden önce uygulamayı silmeyin. Böylece ayarlarınız ve dosyalarınız korunur.

### Ücretsiz Apple Hesabı sınırları

[Apple bu sınırları](https://developer.apple.com/help/account/basics/about-your-developer-account) yandan yüklenen tüm uygulamalar için toplu olarak uygular:

| Sınır | Anlamı |
| --- | --- |
| 7 gün | Uygulamayı 7 gün boyunca başlatabilirsiniz. Ardından yenilersiniz |
| Bir cihazda 3 uygulama | AltStore ve SideStore da sayılır |
| 7 günde 10 uygulama kimliği | Yandan yüklenen her uygulama için en az bir kimlik gerekir. PS Multi Tools bir kimlik kullanır |
| 7 günde 3 cihaz | Uygulamaları en fazla üç cihaza kurabilirsiniz |

Ücretli bir [Apple Developer Program](https://developer.apple.com/programs/) üyeliğiyle uygulama bir yıla kadar çalışır.

[iPhone ve iPad](iOS.md) sayfası uygulamayı anlatır ve araçlarını listeler.

## Emülatörler

Sürümde, sisteminize uygun emülatörleri içeren bir arşiv de vardır, örneğin `PS-Multi-Tools-17.1.0-Emulators-win-x64.zip`. Bu arşive yalnızca yedekleri bilgisayarınızda oynamak için ihtiyacınız olur.

| Sistem | Emülatörler | Yapılması gereken |
| --- | --- | --- |
| Windows | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K, ePSXe | Arşivi PS Multi Tools klasörüne ayıklayın. `Emulators` klasörü bundan sonra `PSMultiTools.exe` dosyasının yanında bulunur |
| Linux | PCSX2, RPCS3, shadPS4, PPSSPP, Vita3K | Arşivi PS Multi Tools klasörüne ayıklayın. `Emulators` klasörü bundan sonra `PSMultiTools` dosyasının yanında bulunur |
| macOS, Apple Silicon | RPCS3, PPSSPP, Vita3K | Emülatörleri `Applications` (Uygulamalar) klasörüne taşıyın |
| macOS, Intel | PCSX2, RPCS3, shadPS4, Vita3K | Emülatörleri `Applications` (Uygulamalar) klasörüne taşıyın |

Linux ve macOS'te PS1 oyunları için [DuckStation](https://www.duckstation.org) emülatörünü kendiniz kurun. Lisansı, başkalarının onu dağıtmasına izin vermez. **Emülatörler** sayfası hangi emülatörlerin bulunduğunu gösterir. Program, kendi kurduğunuz emülatörleri de kullanır. FreeBSD'de emülatörleri `pkg` ile kurun.

## Güncelleme

Program başlarken yeni bir sürüm olup olmadığını kontrol eder. Bunu ayarlarda kapatabilirsiniz.

1. **Hakkında** sayfasını açın ve **Güncellemeleri kontrol et** düğmesine basın.
2. **Kur ve yeniden başlat** düğmesine basın. Program paketi indirir, SHA-256 değerini kontrol eder, dosyalarını yenileriyle değiştirir ve yeniden başlar. Ayarlarınız ve `Tools` klasöründeki kendi dosyalarınız korunur.

Bir dosya değiştirilemezse eski sürüm eksiksiz kalır ve yeniden başladıktan sonra size nedenini bildirir.

17'den önceki sürümler kendi işlevleriyle güncellenir. Bu işlev sürüm 17'yi indirir ve ilk başlatmada eski sürümün yaklaşık 300 dosyasını kaldırır.

Android uygulaması da yeni sürümleri size bildirir. **Hakkında** sayfasında **İndir** düğmesine basın ve indirilen dosyayı açın. Ayarlarınız korunur.

iPhone ve iPad uygulaması da yeni sürümleri size bildirir. Yeni sürümü [eskisinin üzerine kurarsınız](#uygulamayı-yenileme-veya-güncelleme).

## Programın dosyalarını sakladığı yerler

| | Windows | Linux ve FreeBSD | macOS |
| --- | --- | --- | --- |
| Ayarlar ve günlükler | `%APPDATA%\PS Multi Tools` | `~/.config/ps-multi-tools` | `~/Library/Application Support/PS Multi Tools` |
| Kapaklar ve geçici dosyalar | `%LOCALAPPDATA%\PS Multi Tools` | `~/.cache/ps-multi-tools` | `~/Library/Caches/PS Multi Tools` |

Sürüm 16'nın ayarları (`psmt-config.ini`) ilk başlatmada devralınır.

iPhone veya iPad'e yapılan bir kurulumdan sonra ayarlar klasöründe `apple.dat` dosyası da bulunur. Bu dosya oturum bilginizi ve imza anahtarını içerir, parolanızı içermez. Dosyayı yalnızca kendi kullanıcınız okuyabilir. **Telefon ve tablet uygulaması** sayfasındaki **Çıkış yap** düğmesi oturum bilgisini kaldırır.

Android'de ayarlar, kapaklar ve geçici dosyalar uygulamanın içindedir. Araçların oluşturduğu dosyalar `Download/PS Multi Tools` klasöründedir. Ayarlarda başka bir klasör seçebilirsiniz.

iPhone ve iPad'de de ayarlar, kapaklar ve geçici dosyalar uygulamanın içindedir. Araçların oluşturduğu dosyalar, Dosyalar uygulamasında **iPhone'umda > PS Multi Tools** veya **iPad'imde > PS Multi Tools** altındadır. Ayarlarda başka bir klasör seçebilirsiniz.

## Programı kaldırma

Programın klasörünü ve yukarıdaki tabloda belirtilen iki klasörü silin. Linux'ta ayrıca `~/.local/share/applications/ps-multi-tools.desktop` dosyasını silin.
`.pkg` dosyalarını PS Multi Tools ile açıyorsanız önce bunu ayarlarda kapatın.

Android'de uygulamayı diğer uygulamalar gibi kaldırın. `Download/PS Multi Tools` klasöründeki dosyalar kalır.

iPhone ve iPad'de uygulamayı diğer uygulamalar gibi silin. iOS, uygulamanın Dosyalar uygulamasındaki klasörünü de siler, bu yüzden saklamak istediğiniz dosyaları önce başka bir yere taşıyın.
