<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# PSX DVR

PSX (DESR), sabit diskli video kaydedicisi olan PS2'dir. PS Multi Tools, bu sabit diske oyun ve homebrew uygulamaları kurar ve konsol menüsünün dosyalarını değiştirir.

PSX'iniz imzasız programları başlatabilmelidir, örneğin bir FreeMcBoot hafıza kartıyla.

## Sabit diski bağlama

İki yol vardır:

| Yol | Ne gerekir |
| --- | --- |
| Ağ üzerinden | PSX'te bir NBD sunucusu. Open PS2 Loader içinde bir tane vardır. Windows için ayrıca NBD aygıt sürücüsü gerekir, bunu **Projeler** sayfası kurar. Linux için `nbd-client` gerekir. macOS'te bunun için aygıt sürücüsü yoktur |
| Doğrudan | SATA veya IDE adaptörüyle bilgisayara bağlanan PSX sabit diski |

1. **PSX DVR > Projeler** sayfasını açın.
2. Ağ için PSX'in IP adresini girin ve **Bağlan** düğmesine basın. Sabit disk için **Sürücüleri bul** düğmesine basın.
3. Sistem yönetici yetkisi ister, çünkü programlar bu yetki olmadan sürücüleri açamaz. Bu yetkiyi PS Multi Tools'un yalnızca küçük bir bölümü alır.
4. Sürücüyü seçin. Onay sorusunda model ve boyut yazar.

PS Multi Tools yalnızca bir PS2 veya PSX tarafından biçimlendirilmiş sürücüleri kabul eder. Bilgisayar bölümleri olan sürücüler ve çalışan sistemin sürücüsü hiçbir zaman sunulmaz. Program, her değişiklikten önce bunun hâlâ aynı sürücü olduğunu yeniden kontrol eder. Sürücü biçimlendiren bir işlev yoktur.

İlk değişiklikten önce sabit diskin bir kopyasını alın. Yoksa üzerindeki kayıtlar ve oyunlar geri getirilemez.

## Projeler

Proje; bir oyunu veya programı, bunun metinlerini ve PSX menüsü için resimlerini içeren bir klasördür.

1. **Yeni proje** düğmesine basın ve **PS2 oyunu**, **PS1 oyunu** veya **Homebrew** seçeneğini seçin.
2. Disk görüntüsünü veya programı seçin. PS2 oyunları ISO veya CUE dosyalarıdır, PS1 oyunları VCD dosyası olmalıdır. Bunları [POPS dönüştürücü](PS1.md#pops-dönüştürücü) oluşturur.
3. **Verileri yükle**; başlığı, metinleri ve resimleri psxdatacenter.com sitesinden alır. Her şeyi değiştirebilirsiniz.
4. Projeyi kaydedin ve **Hazırla** düğmesine basın. Bu işlem, başlatma programını paketler ve menü için gereken dosyaları oluşturur.
5. **Projeyi kur** sayfasını açın, sürücüyü bağlayın ve **Kur** düğmesine basın.

Kurulu projeleri aynı sayfada güncelleyebilir ve kaldırabilirsiniz. Yalnızca bir kısmı kurulmuş projeler işaretlenir.

### Sizin sağlamanız gereken dosyalar

Bu dosyalar başka geliştiricilere aittir ve kaynak kodda yer almaz. Sayfada eksik dosyanın ve klasörünün adı yazar.

| Dosya | Kullanım amacı |
| --- | --- |
| `KRYPTO.KHN` | Programları PSX için paketleme |
| `EXECUTE.KELF` veya `OPL-Launcher.elf` | PS2 oyunlarını başlatma. Sayfa bu dosyayı indirmeyi önerir |
| `POPSTARTER.KELF`, `POPS.ELF`, `IOPRP252.IMG` | PS1 oyunlarını başlatma |

## Sürücü bölümleri

Tüm bölümleri, kurulu oyunları ve bölümlerin içindeki dosyaları listeler.

- Dosyaları her iki yönde kopyalayın, klasör oluşturun, yeniden adlandırın ve silin.
- Bölüm oluşturun, yeniden adlandırın ve silin. Sistem bölümleri korunur.
- **Oyunu düzenle**, bir PS2 oyununun başlığını, uyumluluk modlarını ve aktarım modunu ayarlar.
- **Sürücü olarak aç**, bir bölümü dosya yöneticisinde gösterir. Windows'ta bunun için [Dokan](https://github.com/dokan-dev/dokany/releases) gerekir. Sürücüdeki diğer değişiklikler, bölüm kapatılana kadar bekler.
- **POPS ve OPL dosyaları** sekmesi, POPS ve Open PS2 Loader için gereken her şeyin bulunup bulunmadığını kontrol eder.

## Menünün dosyaları

Bu sayfalar menünün bir kopyasıyla çalışır. Önce `xosd` veya `_system` klasörünü **Sürücü bölümleri** sayfasıyla sürücüden kopyalayın, değiştirilmemiş bir kopyayı saklayın ve en sonunda değiştirilen dosyaları geri kopyalayın.

| Sayfa | Ne yapar |
| --- | --- |
| Menü dosyaları | Resimleri, videoları, sesleri, yazı tiplerini ve metinleri gösterir ve değiştirir. **Geri yükle** özgün dosyayı geri getirir |
| Menü metinleri | XML ve DIC dosyalarını düzenler ve bir LibreTranslate sunucusuyla çevirir. Kullanma izniniz olan bir sunucunun adresini girin |
| Resim renkleri | Bir resimdeki tek bir rengi değiştirir veya resmin tüm renklerini kaydırır |
