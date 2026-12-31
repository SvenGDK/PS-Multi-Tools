<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Sorun giderme

## Program başlamıyor

| Sistem | Yapılması gereken |
| --- | --- |
| Windows | Önce arşivin tamamını ayıklayın. Programı arşivin içinden başlatmayın. |
| Linux | Dağıtımınıza uygun kurulum betiğini çalıştırın, bkz. [Kurulum](Installation.md). Mesajı görmek için programı bir terminalde başlatın. `Couldn't find a valid ICU package` mesajı, `libicu` paketinin eksik olduğu anlamına gelir. |
| macOS | “PSMultiTools.app Açılmadı”: **Bitti** düğmesine, ardından **Sistem Ayarları > Gizlilik ve Güvenlik** altında **Yine de Aç** düğmesine basın. “PSMultiTools.app hasar görmüş” mesajı, programa ilk başlatmadan önce dosya eklendiyse görünür. İndirme işaretini `xattr -dr com.apple.quarantine /Applications/PSMultiTools.app` ile kaldırın. |
| FreeBSD | `kldstat` ile `linux64.ko` modülünün yüklü olup olmadığını kontrol edin. Modülü `service linux start` yükler. |
| Android | Uygulama için Android 8 veya sonrası gerekir. “Paket, mevcut bir paketle çakıştığından uygulama yüklenemedi” mesajı, cihazda farklı bir imza taşıyan bir sürüm olduğu anlamına gelir, örneğin kendi derlemeniz. Önce o sürümü kaldırın. |
| iPhone ve iPad | “Güvenilir Olmayan Geliştirici”: **Ayarlar > Genel > VPN ve Aygıt Yönetimi** altında Apple Hesabınıza güvenin. “Geliştirici Modu Gerekli”: Modu **Ayarlar > Gizlilik ve Güvenlik** altında açın. “Uygulama Doğrulanamıyor”: Cihazı internete bağlayın ve yeniden deneyin. “PS Multi Tools” Artık Ulaşılabilir Değil: İmzanızın 7 günlük süresi dolmuştur, [uygulamayı yenileyin](Installation.md#uygulamayı-yenileme-veya-güncelleme). |

## Uygulama iPhone veya iPad'e kurulamıyor

| Sorun | Yapılması gereken |
| --- | --- |
| Bilgisayar cihazı bulamıyor | Cihazın kilidini açın ve **Güven** düğmesine dokunun. Başka bir kablo deneyin. Windows'ta PS Multi Tools için Microsoft Store'daki Apple Aygıtları (Apple Devices) uygulaması gerekir. Uygulamayı bir kez açın. Sideloadly için bunun yerine Apple'ın web sayfasındaki iTunes ve iCloud gerekir. |
| “This device has reached the maximum number of installed apps using a free developer profile” | Ücretsiz bir Apple Hesabı, bir cihazda yandan yüklenen üç uygulamaya izin verir. Diğerlerinden birini silin. |
| “Your maximum App ID limit has been reached” | Ücretsiz bir Apple Hesabı 7 günde on farklı uygulama imzalayabilir. Birkaç gün bekleyin veya başka bir Apple Hesabı kullanın. |
| “Could not find AltServer” | Bilgisayarda AltServer'ı başlatın. Cihaz aynı Wi-Fi ağında olmalı veya kabloyla bağlanmalıdır. |
| Apple Hesabınızla giriş yapılamıyor | Parolayı [account.apple.com](https://account.apple.com) adresinde kontrol edin. Ardından PS Multi Tools'u veya kullandığınız diğer programı güncelleyin. Apple, giriş yöntemini zaman zaman değiştirir. |
| “Apple bu hesabı kilitledi” | Hesabın kilidini [iforgot.apple.com](https://iforgot.apple.com) adresinde açın veya başka bir hesap kullanın. Apple, örneğin yanlış parolalar girildiğinde veya uzun süre giriş yapılmadığında hesapları kilitler. |
| “Bu bilgisayarı Apple'a tanıtan sunucuların hiçbiri şu anda kullanılamıyor” | Bu sunucuları gönüllüler işletir. Daha sonra yeniden deneyin veya başka bir program kullanın. |
| Hesabınızda çok fazla sertifika var | PS Multi Tools, hesabınızın sertifikalarını gösterir. Programın yenisiyle değiştirebileceği eski bir sertifika seçin. Bu sertifikayla kurulan uygulamalar, yeniden kurulana kadar çalışmaz. |

[Kurulum](Installation.md#iphone-ve-ipad) sayfası tüm adımları açıklar.

## Uygulama Android cihaza kabloyla kurulamıyor

| Sorun | Yapılması gereken |
| --- | --- |
| Bilgisayar cihazı bulamıyor | Geliştirici seçeneklerinde **USB hata ayıklaması** seçeneğini açın ve veri de aktaran bir kablo kullanın. Bazı üreticiler, web sitelerinde Windows için bir aygıt sürücüsü sunar. |
| “Cihazda USB hata ayıklamasına izin verin” | Cihazın kilidini açın ve soruyu onaylayın. Soru görünmüyorsa kabloyu çıkarın ve yeniden bağlayın. |
| Linux'ta “Kullanıcınızın bu cihaz için yetkisi yok” | udev kurallarını içeren paketi kurun, örneğin Debian ve Ubuntu'da `android-sdk-platform-tools-common`, Arch'ta `android-udev`. Ardından cihazı yeniden bağlayın. |
| “Cihaz kuruluma izin vermedi” | Cihazdaki soruyu onaylayın. Xiaomi cihazlarda geliştirici seçeneklerinde **USB üzerinden yükle** seçeneğini açın. |

## Bir araç, bir programın veya dosyanın eksik olduğunu bildiriyor

Mesajda dosyanın ve klasörünün adı yazar. Dosyayı oraya kopyalayın veya tam sürümü indirin. Tam sürüm, bir güncellemeden daha fazla dosya içerir.
Bazı programlar Sony'ye aittir ve PS Multi Tools ile birlikte gelmez. Bkz. [Harici programlar](External-programs.md).

Bir virüs tarayıcısı, çalıştırılabilir dosyaları veya sürücüleri değiştirdikleri için bazı programları silebilir. Dosyayı geri yükleyin ve PS Multi Tools klasörü için bir istisna ekleyin.

## Linux ve FreeBSD'de ses veya video yok

Linux'ta VLC'yi kurun, bkz. [Kurulum](Installation.md). PS Multi Tools, VLC'nin kütüphanelerini kullanır. Bunlar yoksa sesler, kuruluysa `mpv`, `ffplay` veya `cvlc` ile çalınır.
FreeBSD'de `ffmpeg` veya `mpv` kurun. Orada videolar programın içinde oynatılamaz.

## macOS, bir programın Rosetta gerektirdiğini bildiriyor

Wine ve bazı emülatörler Intel işlemciler için yapılmıştır. Terminalde bir kez `softwareupdate --install-rosetta` komutunu girin.

## macOS programı geçici bir klasörden başlatıyor

Bu, siz `PSMultiTools.app` dosyasını Finder ile taşıyana kadar böyledir. Programdan çıkın, programı `Applications` (Uygulamalar) klasörüne taşıyın ve oradan başlatın. Yoksa güncellemeler ve `Tools` içindeki dosyalar çalışmaz.

## Programın içindeki sayfalar boş kalıyor

Bu sayfalar için sistemin web görünümü gerekir: Windows'ta WebView2 (Windows 11 ile birlikte gelir, Windows 10 için [Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/) sitesindedir), Linux'ta WebKitGTK. Web görünümü yoksa, FreeBSD'de ise her zaman, sayfada tarayıcınızı açan bir düğme görünür.

## Bir indirme başarısız oluyor

- “Dosya artık sunucuda yok”: Proje bu dosyayı kaldırmıştır. Ok düğmesiyle proje sayfasını açın.
- “Bu derlemede indirme sunucusunun adresi yok”: **Ayarlar > İndirmeler** altında bir adres girin veya resmî sürümü kullanın.
- “İndirilen dosyanın sağlama toplamı yanlış”: Dosya aktarım sırasında bozulmuştur. İndirmeyi yeniden başlatın.

## Sorun bildir

1. **Hakkında > Günlük dosyaları** bölümünü açın. En yeni dosya bugünün tarihini taşır. Android uygulamasında dosyayı kaydedebilir veya paylaşabilirsiniz, iPhone ve iPad uygulamasında paylaşabilirsiniz.
2. **Hakkında > Sorun bildir** bölümünü açın ve adımları, sisteminizi ve sürümü açıklayın.
3. Günlük dosyasını ekleyin. Bu dosya, dosyalarınızın yollarını içerir, bu yüzden paylaşmak istemediklerinizi çıkarın.
