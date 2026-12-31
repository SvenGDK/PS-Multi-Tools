<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Kitaplık

Paketler (`.pkg`) veya ayıklanmış uygulamalar içeren bir klasör ekleyin. Filtreler oyunları, güncellemeleri ve eklentileri ayırır.

- Büyük düğme paketi ayıklar veya ayıklanmış bir oyunu emülatörle başlatır.
- **Store bilgileri**, öğenin PlayStation Store sayfasını gösterir.
- **Diğer işlemler** menüsünde paket bilgileri, PARAM.SFO düzenleyici, kopyalama, yeniden adlandırma ve öğeyle ilgili diğer işlevler bulunur.
- Seçilen oyunun müziği varsa çalar.

## Araçlar

### PS4 paket ayıklayıcı

Sahte imzalı paketlerin dosyalarını ayıklar. Bir retail paket için, oluşturulurken kullanılan 32 karakterli geçiş kodu gerekir. Hedef klasör seçilmezse dosyalar paketin yanındaki bir klasöre yazılır.

| Klasör düzeni | Sonuç |
| --- | --- |
| Tek klasör | Dosyalar PS4'ün kullandığı düzendedir, `sce_sys` klasörü de bunun içindedir. Emülatörler ve kitaplık bu düzeni okur |
| Image0 ve Sc0 | Program dosyaları ve sistem dosyaları ayrı klasörlerde, Sony'nin aracının yazdığı gibi |

### PS Classics paketleri

Kendi PS1, PS2 veya PSP oyununuzdan bir paket oluşturur. Bkz. [Tüm konsollar için araçlar](Tools-for-all-consoles.md#ps-classics-paketleri).

### PPPwn

7.50 ila 11.00 firmware sürümleri için ağ exploit'i PPPwn'i başlatır.

1. PS4'ü bir ağ kablosuyla, doğrudan veya bir ağ anahtarı (switch) üzerinden bu bilgisayara bağlayın.
2. Ethernet bağdaştırıcısını ve PS4'ün firmware sürümünü seçin.
3. **PPPwn başlat** düğmesine basın.
4. PS4'te Ayarlar > Ağ > İnternet Bağlantısını Ayarla > LAN Kablosu Kullan > Özel > PPPoE bölümünü açın. Herhangi bir kullanıcı adı ve parola girin ve bağlantıyı test edin.

Windows için [Npcap](https://npcap.com/#download) aygıt sürücüsü gerekir. Eksikse sayfa indirme adresini açar. Linux ve macOS'te bu işlev için PS Multi Tools'u yönetici yetkisiyle başlatın. İşlev FreeBSD'de çalışmaz.

İlk denemeler başarısız olursa **Başarılı olana kadar yeniden dene** seçeneğini açın. İlk başlatma için GoldHEN bir USB sürücüsünde olmalıdır. Sayfanın sonundaki düğmeler GoldHEN'i kopyalar veya indirir.

### USB sürücüsüne yazma

`exfathax.img` gibi bir görüntüyü USB sürücüsüne yazar ve sonucu görüntüyle karşılaştırır.

- Yalnızca çıkarılabilir USB sürücüleri listelenir. Sabit diskler, SSD'ler ve çalışan sistemin sürücüsü hiçbir zaman görünmez.
- Sürücüdeki her şey silinir. Onay sorusunda sürücünün adı ve boyutu yazar.
- Yazma başladığında yönetici yetkisi istenir.

### PUP ayıklayıcı

Şifresi çözülmüş bir PS4 veya PS5 güncelleme dosyasını (`.PUP.dec` veya `.PUP`) parçalarına ayırır. Dosyanın şifresi önce bir konsolda çözülmelidir.

### Store bilgileri

Bir ürünün başlığını, açıklamasını, fiyatını ve resmini içerik kimliğine göre gösterir. Ürünün ait olduğu bölgenin mağazasını seçin.

## Konsol

**Konsol** sekmesinde [PKG gönderici](PS5.md#pkg-gönderici), [Payload gönderici](PS5.md#payload-gönderici), [FTP gezgini](Tools-for-all-consoles.md#ftp-gezgini) ve [Ekran görüntüleri ve videolar](Tools-for-all-consoles.md#ekran-görüntüleri-ve-videolar) bulunur. Hepsi için gereken hizmetleri GoldHEN sağlar, bkz. [Konsola bağlanma](Connect-a-console.md).
