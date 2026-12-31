<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Ayarlar

Değişiklikler hemen uygulanır ve kaydedilir.

## Görünüm ve sistem

| Ayar | Etkisi |
| --- | --- |
| Dil | 18 dil. “Sistemin dili” bilgisayarınızın dilini kullanır. Değişiklik hemen uygulanır, çalışan işlemler devam eder |
| Tema | Gece yarısı, Grafit, Derin mavi veya Açık |
| Sistem açık moddayken açık temayı kullan | Sistemin açık ve koyu modunu izler |
| .pkg dosyalarını PS Multi Tools ile aç | Bir pakete çift tıklamak içeriğini gösterir. Yalnızca Windows ve Linux'ta, geçerli kullanıcı için |

## Konsol adresleri

Konsola bağlanan tüm araçlar bu adresleri kullanır. IP adresini konsolun ağ ayarlarında bulabilirsiniz.

| Alan | Varsayılan |
| --- | --- |
| FTP portu | PS3 için 21, PS4 ve PS5 için 2121 |
| Payload portu | PS4 için 9090, PS5 için 9021 |
| FTP kullanıcısı ve parolası | `anonymous` |

Konsolda gereken hizmetler için bkz. [Konsola bağlanma](Connect-a-console.md).

## İndirmeler

| Ayar | Etkisi |
| --- | --- |
| İndirme klasörü | Dosyaların kaydedildiği yer. “Sıfırla”, sistemin İndirilenler klasörüne geri döner |
| İndirme sunucusu | Eski firmware sürümleri ve resmî sayfası olmayan dosyalar için kendi sunucu adresiniz. Derlemenin sunucusunu kullanmak için boş bırakın |
| Başlangıçta yeni PS Multi Tools sürümlerini kontrol et | Yeni bir sürüm çıktığında bir mesaj gösterir. Onayınız olmadan hiçbir şey kurulmaz |

## Kitaplıklar

| Ayar | Etkisi |
| --- | --- |
| Seçilen oyunun müziğini çal | Bir öğe seçtiğinizde oyunun müziğini başlatır |
| Eksik kapakları internetten indir | Kapaklar [kapak deposundan](https://github.com/SvenGDK/PSMT-Covers) gelir ve önbellekte saklanır |
| Ses düzeyi | Oyun müzikleri ve ses dosyaları için |
| Simgeleri yükle, arka plan resimlerini yükle | Bir PS5 kitaplığı yavaş bir sürücüde veya bağlantıdaysa bunları kapatın. Bu bilgisayardaki yedekler için bir çift, konsol için de bir çift ayar vardır |
| Bir yedeğin hangi dosyaları içerdiğini kontrol et | Dosyaları eksik olan PS5 yedeklerini işaretler |
| Aynı anda okunacak klasör sayısı | Daha yüksek bir sayı SSD'de daha hızlı, sabit diskte daha yavaştır |
| usb2 ila usb7, ext0 ve ext1 içinde ara | Kitaplığın konsolda yedek aradığı yerler |

## Depolama alanı

“Geçici dosyaları sil”, kapakları ve programın yeniden indirebileceği diğer verileri kaldırır. “Ayarlar klasörünü aç”, `settings.json` dosyasının ve günlüklerin bulunduğu klasörü açar.
