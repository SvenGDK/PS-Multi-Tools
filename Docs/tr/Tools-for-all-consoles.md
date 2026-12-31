<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Tüm konsollar için araçlar

## Telefon ve tablet uygulaması

PS Multi Tools'u [iPhone'unuza veya iPad'inize](iOS.md) ya da [Android cihazınıza](Android.md) kurar. Aracı ana sayfadaki **Uygulamayı kur** düğmesiyle açabilir veya aramayla bulabilirsiniz.

![Uygulamayı bir telefona kurma](../images/install-app.png)

| Cihaz | Ne gerekir |
| --- | --- |
| iPhone ve iPad | Bir kablo ve bir Apple Hesabı, ücretsiz bir hesap yeterlidir. Tüm adımları [Kurulum](Installation.md#ps-multi-tools-ile-kurulum) sayfasında bulabilirsiniz |
| Android, kabloyla | USB hata ayıklaması: **Ayarlar > Telefon hakkında** bölümünü açın ve derleme numarasına yedi kez dokunun. Samsung cihazlar bu numarayı **Yazılım bilgileri** altında gösterir. Ardından geliştirici seçeneklerinde **USB hata ayıklaması** seçeneğini açın, cihazı bağlayın ve cihazda bu bilgisayara izin verin |
| Android, kablosuz | Kamera: Sayfadaki QR kodunu okutun. Cihazın tarayıcısı uygulamayı GitHub'dan indirir |

Kabloyla bağlanan Android cihazlar için PS Multi Tools, Google'ın `adb` programını kullanır. Program bilgisayarınızda yoksa sayfa, siz onayladıktan sonra programı Google'dan indirir.

Sayfa her zaman en yeni sürümü kurar. **Dosya seç** ile bilgisayarınızdaki bir `.ipa` veya `.apk` dosyasını kurabilirsiniz. Yeni bir sürümü eskisinin üzerine kurduğunuzda ayarlarınız korunur.

iPhone ve iPad yalnızca imzalı uygulamaları başlatır. PS Multi Tools uygulamayı, Apple'ın hesabınız için oluşturduğu bir sertifikayla imzalar. Bu işlemde şu sunucular yer alır:

| Sunucu | Aldığı veriler |
| --- | --- |
| Apple | Hesabınız, parolayı bildiğinize dair bir kanıt, cihazınızın kimliği ve adı. Apple, hesabınızda bir sertifika ve bir uygulama kimliği oluşturur |
| Gönüllülerin işlettiği bir sunucu, örneğin ani.iloader.app veya ani.sidestore.io | Bu bilgisayar için rastgele bir sayı. Sunucu, bir Mac'in giriş sırasında göndereceği kodları hesaplar. Ne hesabınızı ne de parolanızı alır |

Oturum bilginiz bilgisayarınızda kalır, bu yüzden bir sonraki kurulumda parola gerekmez. **Çıkış yap** düğmesi oturum bilgisini kaldırır. İsterseniz sertifika ve uygulama kimliği de hesabınızdan silinir. Uygulama o zaman cihazlarınızda artık başlamaz.

## Paket bilgileri

PS3, PS4, PS5, PSP ve PS Vita paketlerini, `EBOOT.PBP` ve `PARAM.SFO` dosyalarını ve oyun klasörlerini açar.

| Sekme | İçerik |
| --- | --- |
| Ayrıntılar | Başlık, kimlikler, sürümler, gereken firmware sürümü, tür, bölge, boyut, diller. Her değer kopyalanabilir |
| Dosyalar | Paketin tüm dosyaları, boyutlarıyla. Tek tek dosyalar veya tüm dosyalar kaydedilebilir |
| PARAM.SFO veya param.json | Tüm parametreler. Kaydedilebilir veya düzenleyicide açılabilir |
| Resimler | Simge ve arka planlar, PNG olarak kaydedilir |
| Kupalar | Pakette varsa kupalar ve resimleri |
| Değişiklikler | Bir güncellemenin değişikliklerini anlatan metin (PS4) |
| Sağlama toplamları | CRC-32, MD5, SHA-1 ve SHA-256, ayrıca bunları bilinen bir değerle karşılaştırmak için bir alan |

**Birlikte aç**, dosyayı bu konsolun diğer araçlarına aktarır.

Bazı içerikler kapalı kalır: PS Vita paketlerinin dosyaları için oyunun lisansı gerekir, PS4 kupalarının adları ise şifrelidir.

## PARAM.SFO düzenleyici

PS3, PS4, PSP ve PS Vita PARAM.SFO dosyalarını oluşturur ve düzenler.

1. Bir dosya açın veya **Yeni** altında bir tür seçin.
2. **Form**, bilinen parametreleri anlamlarıyla birlikte gösterir. Çarpı işareti bir parametreyi dosyadan kaldırır, bir değer yazmak parametreyi ekler.
3. **Tüm parametreler**, dosyadaki her şeyi türü ve alan boyutuyla birlikte tablo olarak listeler.
4. **Kaydet** dosyanın yerine yenisini yazar, **Farklı kaydet** yeni bir dosya oluşturur.

Bir alanın arkasındaki sayı, alanın kaç baytının kullanıldığını gösterir. Düzenleyici, konsolun kabul etmeyeceği değerler konusunda uyarır. Tanımadığı parametreler dosyada değişmeden kalır.

## FTP gezgini

Bu bilgisayarın ve konsolun dosyalarını yan yana gösterir.

1. PS3, PS4 veya PS5'i seçin, adresi kontrol edin ve **Bağlan** düğmesine basın.
2. Dosyaları veya klasörleri seçin ve **Yükle** veya **İndir** düğmesine basın. Dosyaları masaüstünden de sürükleyebilirsiniz.
3. Listelerin üstündeki düğmeler klasör oluşturur, yeniden adlandırır ve siler. Silmeden önce, dosyaların adlarını içeren bir onay sorusu görünür.

Klasör zaten varsa birleştirme, değiştirme ve iptal etme arasında seçim yaparsınız.

Sağdaki menüde başka komutlar bulunur. PS4 ve PS5'te sistem klasörlerindeki dosyaları değiştirmeden önce **Sistem klasörlerini yazılabilir yap** komutunu kullanmanız gerekir. Buradaki yanlış değişiklikler konsolu kullanılamaz hale getirebilir, bu yüzden değiştirdiğiniz her dosyanın bir kopyasını saklayın.

## Konsolları bul

Ağınızda PS3, PS4 veya PS5 arar ve adresini tüm araçlar için kaydeder. Aynı arama, her adres alanındaki çanak anten simgeli düğmede de vardır.

- PS4 ve PS5, dinlenme modunda bile adları ve sistem yazılımlarıyla yanıt verir.
- Arama, bir PS3'ü webMAN MOD'un web arayüzünden veya FTP sunucusundan tanır.
- Yalnızca açık portları olan bir cihaz bilinmeyen cihaz olarak görünür. Hangi konsol olduğunu siz seçersiniz.

## Ekran görüntüleri ve videolar

Bir PS4 veya PS5'teki ekran görüntülerini ve videoları bu bilgisayara kopyalar. Konsolda bir FTP sunucusu gerekir, örneğin GoldHEN, etaHEN veya ftpsrv. Konsoldaki dosyalar olduğu gibi kalır.

1. Konsolu seçin ve **Listeyi oku** düğmesine basın.
2. Bir oyun veya istediğiniz dosyaları seçin.
3. **Kopyala** düğmesine basın.

Her oyunun `Captures` içinde kendi klasörü olur. Araç, zaten orada olan dosyaları atlar. Böylece kopyalamayı her oyun oturumundan sonra tekrarlayabilirsiniz.

PS5, HDR ekran görüntülerini JPEG XR (`.jxr`) olarak kaydeder. PS Multi Tools bunları gösterir ve JPG olarak kaydeder. Özgün dosyaları korumak için **HDR ekran görüntülerini JPG olarak kaydet** seçeneğini kapatın.

## Yedekleri yeniden adlandır

Yedeklere tek bir kalıba uyan adlar verir, örneğin `Title [BLES01234]`.

1. Bir klasör seçin. Araç; klasörleri, paketleri ve disk görüntülerini bulur, isterseniz tüm alt klasörlerde de arar.
2. Bir kalıp seçin veya kendi kalıbınızı yazın. Düğmeler şu alanları ekler:

| Alan | İçerik |
| --- | --- |
| `{Title}` | Oyunun başlığı |
| `{Id}` | Başlık kimliği |
| `{Region}` | Bölge: Europe, USA, Japan, Asia, Korea veya China |
| `{Version}` | Oyunun sürümü |
| `{Type}` | Tür: Game, Update veya Add-on |
| `{Console}` | PS3, PS4 vb. |
| `{ContentId}` | Bir paketin içerik kimliği |
| `{Firmware}` | En düşük firmware |
| `{Redump}` | Diskin Redump veritabanındaki adı, PS3 görüntüleri için |
| `{Name}` | Şu anki ad |

3. Liste, herhangi bir şey değişmeden önce tüm yeni adları gösterir. Zaten var olan adlar işaretlenir ve atlanır.
4. **Yeniden adlandır** düğmesine basın.

**Kapakları ve anahtarları da yeniden adlandır** açıkken aynı adlı dosyalar da yeni adı alır. CUE dosyaları, BIN dosyalarını bulmaya devam edecek şekilde değiştirilir. **Son işlemi geri al**, program yeniden başlatıldıktan sonra da tüm öğelere eski adlarını geri verir.

## Disk yazma

ISO görüntülerini CD, DVD ve Blu-ray disklere yazar.

1. Boş veya yeniden yazılabilir bir disk takın ve sürücüyü seçin.
2. Görüntüyü seçin. Sayfa, görüntünün diske sığıp sığmadığını gösterir.
3. **Diske yaz** düğmesine basın.

| Seçenek | Anlamı |
| --- | --- |
| Yazdıktan sonra diski kontrol et | Diski yeniden okur ve görüntüyle karşılaştırır. Bu, yaklaşık olarak yazma işlemi kadar sürer |
| Diski sonlandır | Sonradan hiçbir şey eklenemez. Sonlandırılmış diskleri daha fazla oynatıcı ve konsol okur |
| Hız | Diskler kötü okunuyorsa daha düşük hızlar yardımcı olur |

İçinde veri olan yeniden yazılabilir diskler, size sorulduktan sonra silinir. **Diski sil** yalnızca bunu yapar.

Windows ve macOS, diske kendi işlevleriyle yazar. Linux ve FreeBSD için `xorriso` paketi gerekir.

## PS Classics paketleri

Kendi PS1, PS2 veya PSP oyununuzdan PS4 veya PS5 için bir paket oluşturur. Paket, kaynak kodda yer almayan bir emülatör içerir. Sayfada, emülatörün hangi klasöre ait olduğu yazar: `Tools/PS4/emus`.

1. Oyunun konsolunu seçin ve diskleri doğru sırayla ekleyin.
2. Başlık ve başlık kimliği diskten gelir. Gerekirse bunları değiştirin. Başlık kimliği aynı olan iki paket, konsolda birbirinin yerini alır.
3. Simgeyi ve arka planı seçin veya emülatörün resimlerini kullanın.
4. Emülatörün ayarlarını yalnızca oyun gerektiriyorsa değiştirin. Sayfa, birçok PS2 oyunu için bir veritabanındaki ayarları önerir.
5. Bir çıktı klasörü seçin ve **Paket oluştur** düğmesine basın.

Konsol sahte imzalı paketleri kabul etmelidir, örneğin PS4'te GoldHEN ile.

| Seçenek | Ne için kullanılır |
| --- | --- |
| Paketi sıkıştır | Daha küçük bir paket. Oyun başlamıyorsa bunu kapatın |
| LibCrypt değeri (PS1) | Bu kopya korumasını kullanan Avrupa PS1 oyunları. Bilinen değerler otomatik olarak doldurulur |
| Hafıza kartı (PS2) | Oyunun hafıza kartlarında kendi oyun kayıtlarınız |
| Geniş ekran yaması (PS2) | Veritabanında yaması olan oyunlar için 16:9 görüntü |
| EBOOT.BIN dosyasının şifresini çöz (PSP) | PSP oyunlarının çoğu. Emülatör yalnızca şifreli olmayan programları başlatır |

## Emülatörler

Her konsolun emülatörlerini ve kullanılan programı gösterir. PS Multi Tools, kurulu emülatörleri ve [emülatör arşivindeki](Installation.md#emülatörler) emülatörleri kendisi bulur. **Program seç** ile başka bir program ayarlayabilirsiniz.

Bazı emülatörler, oyunları başlatmadan önce kendi konsolunuzdan dosyalar gerektirir. **BIOS dosyası ekle**, bir PS1 veya PS2 BIOS dosyasını doğru klasöre kopyalar. PS3 ve PS Vita firmware'i, ilk kez bir oyun başlattığınızda kurulur.
