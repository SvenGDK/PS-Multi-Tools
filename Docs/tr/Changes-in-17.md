<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# Sürüm 17'deki değişiklikler

## Sürüm 17.1

### Yenilikler

- [iPhone ve iPad uygulaması](iOS.md), araçların çoğunu, tüm indirmeleri ve tüm rehberleri iOS 17 ve sonrasına getirir. iPhone Duo ile de uyumludur. Uygulama App Store'da yok, onu [kendi Apple Hesabınızla kurarsınız](Installation.md#iphone-ve-ipad).
- [Android uygulaması](Android.md), bunları Android 8 ve sonrası yüklü telefonlara, katlanabilir cihazlara ve tabletlere getirir.
- PS Multi Tools [bu uygulamaları cihazınıza kurar](Tools-for-all-consoles.md#telefon-ve-tablet-uygulaması). iPhone ve iPad uygulamasını Apple Hesabınızla imzalar, bu yüzden başka bir programa ihtiyacınız olmaz. Android cihazlar için yalnızca bir kablo veya QR kodu gerekir.
- [PKG gönderici](PS5.md#pkg-gönderici) artık PS4'e de paket kurar. Remote Package Installer, GoldHEN, etaHEN, ezRemote ve pkg-sender alıcısıyla çalışır. Birkaç paketi art arda gönderir ve bölünmüş paketleri gönderirken birleştirir.
- [Konsolları bul](Tools-for-all-consoles.md#konsolları-bul), ağınızda PS3, PS4 veya PS5 arar ve adresi sizin için doldurur.
- [Ekran görüntüleri ve videolar](Tools-for-all-consoles.md#ekran-görüntüleri-ve-videolar), bir PS4 veya PS5'teki kayıtlarınızı kopyalar ve HDR ekran görüntülerini JPG'ye dönüştürür.
- PS Multi Tools, JPEG XR resimlerini (`.jxr`) gösterir.
- Tüm rehberler 18 dilde, bu depoda ve [psmulti.tools](https://psmulti.tools) sitesinde bulunur.
- Linux ve FreeBSD kurulum betikleri, iletilerini sisteminizin dilinde gösterir.

### Düzeltilen sorunlar

PS5 ve PS4:

- PS5 kitaplığı, oyun klasörleri için **Diğer işlemler** menüsünü açar. Eskiden program bu sırada kapanıyordu. [moisesbueno](https://github.com/moisesbueno) bu sorunu buldu ve bir düzeltme gönderdi.
- **PS5 paketi oluştur**, bir klasördeki tüm dosyaları paketler. Eskiden, `decrypted` klasöründe okunabilir kopyası olan bir programın yanındaki dosyalar pakette eksikti.
- **PS5 paketini ayıkla**, başka araçların paketlerinde bulunabilen bir sıkıştırılmış dosya biçimini daha okur.
- **PS5 paketini kontrol et**, paketin içerik kimliği bozuk olduğunda da raporunu gösterir.
- **Bölünmüş paketleri birleştir**, bir klasördeki paketlerden biri bozuk olsa da diğer tüm paketleri bulur ve son parçanın tam olmadığını her durumda fark eder.
- **Oyun güncellemeleri** ve **Bölünmüş paketleri birleştir**, yalnızca iki dosyadan oluşan güncellemeleri de birleştirir, örneğin YouTube güncellemesini.
- PS5 kitaplığı ve **Yedekleri yeniden adlandır**, böyle bir güncellemenin iki dosyasını bir arada tutar.
- **Oyun güncellemeleri**, bir sunucu kabul ettiğinizden farklı bir sertifika gösterirse yeniden sorar.
- **Homebrew yöneticisi**, `homebrew.js` içindeki `${window.workingDir}/media` gibi yolları okur ve kaydeder. Ortam değişkenlerine `ENV` adını veren betiklerin değişkenlerini de gösterir. ROM'lar ve medya dosyaları homebrew klasörünün dışında olabilir, örneğin `/mnt/usb0/roms` içinde. Argümanlardaki yorumlar, betiği kaydettiğinizde artık betiği bozmaz.
- **param.json düzenleyici** ve **manifest.json düzenleyici**, bir dosyada liste yerine metin varsa ne yapmanız gerektiğini söyler. Yeni bir dosya başka bir dosyanın yerini almadan önce size sorarlar.
- **Çekirdek günlüğü** yalnızca gördüğünüz metne göre filtreler. Gizli öncelik numaraları artık dikkate alınmaz.
- **Payload derleyici**, GitHub'da kısa bir aksaklık olduğunda bekler. Eskiden derleme devam ettiği halde hata bildiriyordu.
- **PUP ayıklayıcı**, sağlama toplamı yanlış olan her parçayı bildirir.
- **Kaynak dosyaları (RCO)**, bozuk öğeleri adlarıyla bildirir ve atlar. Eskiden bunların sıkıştırılmış baytlarını hiçbir mesaj göstermeden kaydediyordu.

Diğer konsollar:

- **PS3 ISO araçları**, bir görüntü oluştururken veya parçalarını birleştirirken bölünmüş bir dosyanın eksik parçasını adıyla bildirir. Eskiden yeni görüntü, hiçbir mesaj gösterilmeden eksik kalıyordu.
- **PS3 ISO araçları**, görüntülerin şifresini ps3dec programı olmadan çözer. Bu program Windows'ta şifreli alanların dışındaki bazı sektörleri bozuyordu. Sayfa artık ilerlemeyi gösterir ve yanlış bir anahtarı görüntüyü yazmadan önce fark eder.
- **PS3 ISO araçları**, aynı adlı bir dosyayı ayıklarken eski parçaları veya eski tam dosyayı siler. Daha önce eski ve yeni parçalar birbirine karışıyordu. Yeni bir görüntüde artık aynı adlı iki dosya bulunmaz.
- **TAR düzeltici**, Sony'nin kendi arşivlerindeki sahip bilgisini yazar. Kullanıcı kimliği eskiden yanlıştı.
- **webMAN MOD**, yeni bir adresin altında hiçbir zaman başka bir konsolun sıcaklıklarını göstermez.
- **BIN/CUE dönüştürücü**, seçenekleri bir diskin hiçbir izine uymuyorsa bunu bildirir ve sonraki diskle devam eder.
- **BIN/CUE dönüştürücü** ve **POPS dönüştürücü**, birlikte eklediğiniz bir CUE dosyasını ve yanındaki BIN dosyalarını tek bir disk olarak alır. Eskiden her dosya ayrı bir işlem oluyordu.
- **CSO dönüştürücü**, sayfaya bir dosya bıraktığınızda doğru yönü seçer.
- **Hafıza kartları**, iki öğe aynı klasörü gösterdiğinde de bozuk kartların alanını doğru hesaplar ve boşaltır. Başında veya sonunda boşluk olan adlar doğru dosyayı gösterir.
- **FTP gezgini**, bir adın sonundaki boşlukları korur. `/data/a ` silinirken `/data/a` artık etkilenmez. Bir dosyayı yeniden adlandırmak hiçbir zaman başka bir dosyanın üzerine yazmaz.
- Bozuk DAX görüntüleri, UDF diskleri, PAK arşivleri ve CUE dosyaları için anlaşılır bir mesaj gösterilir.

Tüm sayfalar:

- Bir listeye iki kez bıraktığınız bir dosya, artık diğer dosyaları listeden çıkarmaz.
- Bir klasör zaten yeni dosyanın adını taşıyorsa anlaşılır bir mesaj görünür.
- Dosya ve klasör alanları, boşlukla biten yolları kabul eder. Bu, Linux ve macOS'te önemlidir.
- Kitaplıklar, kapakları siz ayarlarda açar açmaz gösterir.
- Konsol adresinin yanındaki **Test et** düğmesi yalnızca gördüğünüz adresin yanıtını gösterir.

## Sürüm 17.0'daki yenilikler

- Birçok ayrı pencere yerine kenar çubuklu tek bir pencere. Her konsolun kitaplığı, araçları, indirmeleri, bağlantısı ve rehberleri tek bir sayfada.
- 18 dil, sağdan sola yazılanlar da dahil. Program, sistemin dilinde açılır.
- Dört tema: Gece yarısı, Grafit, Derin mavi ve Açık.
- Ctrl+K ile, macOS'te Cmd+K ile tüm araçlarda, indirmelerde ve konsollarda arama.
- Dosyalar ve klasörler her yere bırakılabilir. Program bunları içeriklerinden tanır.
- Her işlemde ilerleme, günlük ve iptal düğmesi bulunur. İşlemler sayfası tüm işlemleri ve indirmeleri listeler.
- İndirmeler GitHub'daki en yeni sürümü izler, bir kesintiden sonra devam eder ve SHA-256 ile kontrol edilir.
- PS3, PS4, PS5 ve PS Vita için en yeni sistem yazılımı doğrudan Sony'den.
- Kitaplıklar klasörlerini hatırlar, kapakları webMAN MOD için yedeklerin yanına, listeyi de tablo olarak kaydeder.
- Dosyalara ve klasörlere verilen bağlantılar tüm kitaplıklarda ve araçlarda çalışır, örneğin başka bir sürücüdeki oyunlara verilenler.
- `.pkg` dosyaları çift tıklamayla açılabilir.
- Windows, Linux ve macOS için emülatörler içeren ayrı bir arşiv.
- PS5 paketleri yayınlama araçları olmadan oluşturulur. Paketler, içlerindeki tüm programlarla birlikte `kstuff` kullanan konsollar için sahte imzalanır.
- PS5 paketleri ve uygulama klasörleri konsola gönderilmeden önce kontrol edilebilir. Kontrol, başlatılamayan programları adlarıyla gösterir ve bozuk dosyaları bulur.
- Bir PS5 diskinin parçaları tek pakette birleştirilir ve diskin sağlama toplamlarıyla kontrol edilir.
- [psmulti.tools](https://psmulti.tools) web sitesi tüm araçları ve belgeleri gösterir.
- Program tüm sistemlerde kendini günceller. Bir sorun çıkarsa eski sürüm eksiksiz kalır.

## Sürüm 17.0'daki teknik değişiklikler

- C# 14 ve Avalonia 12 ile .NET 10.
- .NET çalışma zamanı programla birlikte gelir. Windows ve macOS'te ilk başlatmadan önce hiçbir şey kurmanız gerekmez.
- Harici programların çoğunun yerini kendi kodumuz aldı. Kalanlar için bkz. [Harici programlar](External-programs.md). Böylece işlevler her sistemde aynı şekilde çalışır.
- Gömülü Chromium tarayıcısı kaldırıldı. Sayfalar, sistemin web görünümünü kullanır.
- Ayarlar artık programın yanında değil, kullanıcının klasöründedir. Eski ayarlar devralınır.

## Sürüm 17.0'da düzeltilen sorunlar

| Sorun | Çözüm |
| --- | --- |
| [#8](https://github.com/SvenGDK/PS-Multi-Tools/issues/8) PS3'te kapaklar ve ağ klasörleri | Kitaplıklar, kapakları yedeklerin yanına resim olarak kaydeder. PS3 kitaplığı; sabit diski, USB sürücülerini ve ps3netsrv ağ klasörlerini konsoldan okur. Yeni bir sayfa yedekleri yeniden adlandırır |
| [#20](https://github.com/SvenGDK/PS-Multi-Tools/issues/20), [#24](https://github.com/SvenGDK/PS-Multi-Tools/issues/24) PS Classics oluşturucu çöküyor | Oluşturucu yeniden yazıldı ve `crc` programına ihtiyaç duymuyor |
| [#23](https://github.com/SvenGDK/PS-Multi-Tools/issues/23) macOS sürümü başlamıyor | macOS sürümü, Linux için yapılmış parçalar kullanıyordu. Artık Apple Silicon ve Intel için eksiksiz bir Mac uygulaması: imzası, kendi menüsü ve macOS kısayolları var |
| [#27](https://github.com/SvenGDK/PS-Multi-Tools/issues/27) FIH biçimindeki PS5 paketleri | Kitaplıkta, görüntüleyicide ve paket bilgilerinde destekleniyor |
| [#28](https://github.com/SvenGDK/PS-Multi-Tools/issues/28) PS3 görüntüsünün şifresini çözerken anlaşılmayan alanlar | Her işlemin, alanları adlandırılmış kendi sayfası var |

### Programın tamamı

- Güncelleme kontrolü her zaman “Güncelleme bulundu”, bağlantı yokken de “güncel” diyordu.
- Dosyalar, klasörler ve ayar dosyası yalnızca program kendi klasöründen başlatıldığında bulunuyordu.
- Bir kitaplık yüklenirken tek bir okunamayan klasör veya bozuk dosya programı kapatıyordu. Bu tür öğeler artık “atlandı” olarak ve nedeniyle birlikte listelenir.
- Yedek kopyalama, bir hatadan sonra bile her zaman “başarılı” diyordu. Linux ve macOS'te kopya yanlış yere yazılıyordu.
- Kitaplıkları yükleme, paket arama ve FTP aktarımları pencereyi saniyelerce veya dakikalarca kilitliyordu.
- Müzik, pencere kapatıldıktan sonra da çalmaya devam ediyordu. Oynatıcı eksikse program kapanıyordu.
- İndirmeler, pencereleri kapatıldıktan sonra görünmeden devam ediyor veya sormadan bir dosyanın üzerine yazıyordu.
- Ayar dosyası henüz yoksa değiştirilen ayarlar kayboluyordu.
- Linux ve macOS'te programların bir güncellemeden sonra çalıştırma izni olmuyordu.
- FreeBSD'de programın sesi yoktu ve sayfaları FreeBSD'de bulunmayan paketlerin adını veriyordu. Ses, USB sürücüleri, diske yazma, PS3 için ağ sunucusu ve Windows programları artık orada da çalışıyor.

### PS1, PS2 ve hafıza kartları

- Genişletilmiş başlık kimliği araması hiçbir zaman kimlik bulmuyordu. Klasör adları farklı olan veya Japonya, Kore ya da Asya kimliği taşıyan diskler başlıksız kalıyordu.
- CSO görüntüleri kimlik, başlık ve kapak olmadan listeleniyordu.
- “PS4 veya PS5'e gönder”, oyunu payload alanına koyuyordu.
- BIOS dosyaları yanlış yere kopyalanıyordu, bu yüzden ePSXe her başlatmada yeniden soruyordu.
- POPS dönüştürücü bazı diskler için yanlış süreler yazıyor ve eklediği sessizlikte rastgele veriler bırakıyordu.

### PS3

- Görüntülerin şifresini çözme Linux'ta hiç çalışmıyordu.
- Firmware ayıklayıcı, daha yeni firmware dosyalarının ortasında duruyordu.
- Programla gelen `fwpkg`, CoreOS paketlerini şifrelerken sonlarını kesiyordu.
- Kaynak dosyalarının dökümünü alan aracın tanım dosyaları eksikti, bu yüzden araç çalışamıyordu.
- ps3netsrv klasör listeleri, konsolda yalnızca ilk klasörü gösteriyordu.

### PS4

- Homebrew paketleri ve başka konsolların paketleri kitaplığı kapatıyordu.
- “PPPwn'i durdur” ikinci bir PPPwn başlatıyordu. Linux ve macOS'te PPPwn hiç çalışamıyordu.
- Linux ve macOS'te paket ayıklayıcı başlatılamıyordu.
- PS Classics oluşturucu: Windows'ta çalışmıyordu, hafıza kartı ve yapılandırma için yanlış dosyaları alıyordu, ayarları kaybediyordu, bozulmuş resimler paketliyordu ve rastgele başarı veya hata bildiriyordu.

### PS5

- Bir oyunu yeniden adlandırmak veya türünü değiştirmek, programın tanımadığı tüm değerleri `param.json` dosyasından siliyordu.
- FIH biçimindeki paketler atlanıyordu ve ilerleme penceresi açık kalıyordu.
- Tek bir bozuk yedek, kitaplığın geri kalanları yüklemesini engelliyordu.
- “Uygulama güncellemelerini engelle”, “Bildirim yöneticisi” ve “Web tarayıcısı kurulumu”, yeni veritabanı ulaşmadan önce konsoldaki veritabanını siliyordu. Bağlantı kesilirse konsol veritabanısız kalabiliyordu.
- Web tarayıcısı kurulumundaki “Kurulumdan önce kontrol et” ve FTP dökümü bağlanamıyordu.
- Kısayol ve paket oluşturucular bir hatadan sonra “PKG oluşturuldu!” diyordu.
- Paket projesindeki bir klasör, üst klasörünün adını alıyordu.

### PSX DVR

- PSX sayfaları sürüm 16'da çalışmıyordu. Sürüm 15'in tüm işlevleri geri geldi, artık Linux için de.
- Sürüm 15, uygun görünen ilk sürücüyü kullanıyordu. Artık sürücüyü siz seçersiniz ve sürücü her değişiklikten önce yeniden kontrol edilir.
- Harici bir programdaki hatadan sonra kurulum devam ediyordu. Artık hata mesajıyla durur.

### PSP ve PS Vita

- PARAM.SFO dosyalarındaki sayılar yanlış okunuyordu, örneğin bölge.
- PS4 için PSP paketlerinin ihtiyaç duyduğu `pspdecrypt`, güncel Linux dağıtımlarında başlamıyordu.
- Linux için `pkg2zip` yalnızca 2023 ve sonrasında çıkan dağıtımlarda başlıyordu.
- Apple işlemcili Mac'lerde `pkg2zip` ve `rcomage` Rosetta gerektiriyordu.

## Sürüm 17.0'da kaldırılanlar

- Otomatik lisanslı NoPayStation tarayıcısı ve zRIF anahtarlarının çevrimiçi araması. PS Vita paket ayıklayıcı, sizin girdiğiniz zRIF anahtarını kullanır.
- PS2 oyunları için DNAS yamalayıcı.
- PS Vita yedek görüntüleri (`.psvimg`) sayfası. Bu sayfada yalnızca “Henüz hazır değil” yazıyordu.
- Artık hiçbir yerde bulunmayan indirmeler.
- Programla gelen ffplay, npcap ve Chromium. Program sesleri kendisi çalar, Npcap resmî sayfasından gelir.
