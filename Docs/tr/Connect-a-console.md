<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Konsola bağlanma

Bilgisayar ve konsol aynı ağda olmalıdır. Konsolun IP adresini **Ayarlar > Konsol adresleri** altında bir kez girin. Tüm araçlar bu adresi kullanır.

Adresi konsolda şurada bulursunuz:

| Konsol | Menü |
| --- | --- |
| PS3 | Ayarlar > Ağ Ayarları > Ayarlar ve Bağlantı Durumu Listesi |
| PS4 | Ayarlar > Ağ > Bağlantı Durumunu Görüntüle |
| PS5 | Ayarlar > Ağ > Bağlantı Durumu > Bağlantı Durumunu Görüntüle |

Yönlendiricinizde konsola sabit bir adres verin. Yoksa adres, bir yeniden başlatmadan sonra değişebilir.

[Konsolları bul](Tools-for-all-consoles.md#konsolları-bul), ağda arama yapar ve adresi sizin için doldurur.

## Konsoldaki hizmetler

Bir konsol yalnızca üzerinde bir hizmet çalışıyorsa yanıt verir. Bu hizmetler özel firmware'e (CFW) veya payload'lara aittir.

### PS3

| Hizmet | Port | Sağlayan |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Web arayüzü | 80 | webMAN MOD |

### PS4

| Hizmet | Port | Sağlayan |
| --- | --- | --- |
| Payload alıcısı | 9090 | GoldHEN (BinLoader Server). Her payload'dan sonra kapanır ve yeniden açılması gerekir |
| Payload alıcısı | 9020, 9021 | Exploit sunucuları, ELF yükleyicisi |
| FTP | 2121 | GoldHEN |
| Paket kurulum hizmeti | 12800 | Remote Package Installer |

### PS5

| Hizmet | Port | Sağlayan |
| --- | --- | --- |
| ELF yükleyicisi | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Çekirdek günlüğü | 3232, 9081 | klogsrv, etaHEN |
| Paket kurulum hizmeti | 9090, 12800 | etaHEN |
| Paket kurulum hizmeti | 12800 | pkg-sender alıcısı |
| Paket kurulum hizmeti | 9040 | ezRemote |
| Web arayüzü | 8080 | websrv |
| Shell | 2323 | shsrv |
| Payload yöneticisi | 8084 | Payload Manager |

PS5 sayfasındaki **Port kontrolü** aracı, bunlardan hangilerinin yanıt verdiğini gösterir.

## PS5'te izlenecek sıra

1. Firmware sürümünüze uygun exploit'i başlatın. Bağlantıları **Rehberler** sekmesinde bulabilirsiniz.
2. Exploit bir ELF yükleyicisi başlatmıyorsa bir ELF yükleyicisi veya etaHEN gönderin.
3. FTP gerektiren bir araç kullanmadan önce `ftpsrv` veya etaHEN gönderin.
4. Aracı PS Multi Tools'ta açın.

Payload'lar **İndirmeler** sekmesindedir. Bunları **Payload gönderici** aracı gönderir.

## Bilgisayardaki hizmetler

Bazı işlevler ters yönde çalışır, yani konsol bilgisayara bağlanır:

| İşlev | Bilgisayardaki port |
| --- | --- |
| PS3 ağ sunucusu (ps3netsrv) | 38008 |
| PKG gönderici | 19397, GoldHEN üzerinden gönderirken ayrıca 19398. İlkini aracın sayfasında değiştirebilirsiniz |

Güvenlik duvarı bu bağlantılara izin vermelidir. Windows, hizmet ilk kez başladığında izin ister. Özel ağları seçin. Linux'ta porta izin verin, örneğin `sudo ufw allow 38008/tcp` ile.

## Konsol yanıt vermiyor

1. Hizmetin çalışıp çalışmadığını kontrol edin. Konsolu yeniden başlattıktan sonra hizmeti de yeniden başlatmanız gerekir.
2. Konsoldaki IP adresini kontrol edin. Adres değişmiş olabilir.
3. PS5 için **Port kontrolü** aracını, PS3 için webMAN MOD'un web arayüzünü açın.
4. Dinlenme modu ağ hizmetlerini kapatır.
5. macOS'te PS Multi Tools'a Sistem Ayarları > Gizlilik ve Güvenlik > Yerel Ağ altında izin verin. iPhone ve iPad'de Ayarlar > Gizlilik ve Güvenlik > Yerel Ağ altında izin verin.
6. Bilgisayardaki, telefondaki veya tabletteki bir VPN ev ağını gizleyebilir. Denemek için VPN'i kapatın.
