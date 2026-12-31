<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# PS3

## Kitaplık

Yedeklerinizin bulunduğu bir klasör ekleyin. Kitaplık şunları bulur:

- disk görüntüleri (`.iso`), bölünmüş olanlar da (`.iso.0`, `.iso.1`)
- `PS3_GAME` içeren oyun klasörleri
- paketler (`.pkg`)
- `PSXISO`, `PS2ISO` ve `PSPISO` klasörlerindeki PS1, PS2 ve PSP yedekleri

Ayrıntılarda kimlik, sürüm, gereken firmware sürümü ve bir görüntünün şifreli olup olmadığı görünür.

### Konsoldaki yedekler

**Konsoldan yükle**, PS3'ün yedeklerini okur: sabit diskten, USB sürücülerinden ve webMAN MOD'un kullandığı tüm ağ klasörlerinden. PS3 açık ve webMAN MOD çalışıyor olmalıdır. Önce konsolun adresini **Konsol** sayfasında girin.

Her iki yerden de yedek varsa **Bu bilgisayar** ve **Konsolda** filtreleri görünür.

### İşlemler

| Yedek | İşlemler |
| --- | --- |
| Bu bilgisayardaki görüntü veya klasör | RPCS3 ile oynama, ISO oluşturma veya ayıklama, yamalama, bölme, şifresini çözme, PS3'e kopyalama |
| Paket | Ayıklama, ayrıntıları gösterme, PS3'e kopyalama |
| Konsoldaki yedek | Bağlama ve oynama, bağlama, başlatma, kurma, bu bilgisayara kopyalama |

RPCS3 oyun klasörlerini okur, bu yüzden bir ISO görüntüsü RPCS3 için sürücü olarak bağlanır. RPCS3 ayrıca PS3 firmware'ine ihtiyaç duyar. Firmware dosyasını yalnızca bir kez seçersiniz.

## Araçlar

### PS3 ISO araçları

| İşlem | Ne yapar | Ne seçersiniz |
| --- | --- | --- |
| Oluştur | Bir oyun klasöründen görüntü oluşturur | `PS3_GAME` içeren klasör |
| Ayıkla | Bir görüntünün tüm dosyalarını bir klasöre yazar | ISO dosyası |
| Yamala | Oyunun istediği firmware sürümünü düşürür | ISO dosyası ve en düşük firmware |
| Böl | Bir görüntüyü FAT32 sürücüler için parçalara böler | ISO dosyası |
| Birleştir | Parçaları yeniden birleştirir | `.iso.0` veya `.66600` ile biten parça |
| Şifresini çöz | Bir disk görüntüsünün şifresini çözer | Şifreli ISO dosyası ve disk anahtarı |

#### Bir görüntünün şifresini çözme

1. **Şifresini çöz** işlemini ve şifreli ISO dosyasını seçin.
2. PS Multi Tools disk anahtarını arar: görüntünün yanındaki `.dkey` ve `.key` dosyalarında ve varsa `Tools/dkeydb.html` listesinde. Bulunan anahtar otomatik olarak doldurulur.
3. Anahtar bulunamazsa 32 karakteri kendiniz girin veya anahtar dosyasını seçin.
4. **Şifresini çöz** düğmesine basın. Özgün dosya kalır, yeni görüntü başka bir ad alır.

Program, görüntüyü yazmadan önce anahtarı dener. Oyun dosyaları okunamıyorsa anahtarın yanlış olduğunu bildirir ve hiçbir şey yazmaz.

### PS3 ve PSP paket ayıklayıcı

Homebrew paketleri dahil, bir paketin tüm dosyalarını ayıklar. Mağaza oyunlarının dosyaları lisanslarıyla şifreli kalır (EDAT, SDAT).

### PS3 ile paylaş

`ps3netsrv` programını başlatır. Böylece PS3, bu bilgisayardaki yedekleri ağ üzerinden çalıştırır.

1. Bir klasör seçin. PS3, yedekleri bu klasörün `GAMES`, `PS3ISO`, `PS2ISO`, `PSXISO` ve `PSPISO` alt klasörlerinde arar. **Alt klasörleri oluştur** eksik olanları ekler.
2. **Paylaşımı başlat** düğmesine basın. Windows, programın ağı kullanıp kullanamayacağını bir kez sorar. Özel ağlar için izin verin.
3. PS3'te webMAN MOD'un ayarlarını (Setup) açın, ağ sunucularından birini (net0 ila net4) etkinleştirin ve sayfada gösterilen adresi ve portu girin.
4. webMAN MOD'a oyunları taratın. Yedekler XMB'de görünür.

Yedekler birden fazla sürücüdeyse **ps3netsrv klasör listeleri** aracını kullanın ve tek bir klasör yerine listeleri paylaşın. Intel işlemcili bir Mac'te yalnızca tek bir klasör paylaşılabilir, çünkü bu Mac'ler için yalnızca daha eski bir `ps3netsrv` vardır.

### webMAN MOD

PS3'e komutlar gönderir: diskleri başlatma, çıkarma ve bağlantılarını kaldırma, video kaydetme, oyunları tarama, web sayfası açma, paket ve tema kurma, sıcaklıkları gösterme, yeniden başlatma ve kapatma. **Web arayüzü** sekmesi, webMAN MOD sayfalarını programın içinde gösterir.

**Paket indir**, PS3'ün bir paketi bir adresten kendisinin indirmesini sağlar. webMAN MOD adresleri `&` işaretinde keser, bu tür adresler çalışmaz.

### CoreOS araçları

Bir PS3 firmware'inin CoreOS bölümüyle çalışır: şifresini çözme, ayıklama, paketleme ve şifreleme. Değiştirilmiş firmware dosyaları bir konsolu kullanılamaz hale getirebilir. PS Multi Tools, şifrelemeden sonra yeni paketin şifresini yeniden çözer ve paketi karşılaştırır. Bozuk bir paket silinir ve bir mesaj gösterilir.

### Diğer araçlar

- **PS3 firmware ayıklayıcı**, `PS3UPDAT.PUP` dosyasını içindeki tüm arşivlerle birlikte ayıklar.
- **PS3 ve PSP kaynak dosyaları**, RCO dosyalarını XML, resim ve ses dosyalarına ayırır ve bunları yeniden RCO haline getirir.
- **TAR düzeltici**, TAR arşivlerindeki sahip bilgilerini PS3 güncelleyicisi için düzeltir.
- **SELF okuyucu**, imzalı programların üst bilgisini gösterir.
- **PARAM.SFO düzenleyici**, **Paket bilgileri** ve **FTP gezgini**: bkz. [Tüm konsollar için araçlar](Tools-for-all-consoles.md).
