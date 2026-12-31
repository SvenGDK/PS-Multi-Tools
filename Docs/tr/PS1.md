<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# PS1

## Kitaplık

Disk görüntüleri içeren bir klasör ekleyin: CUE dosyasıyla birlikte BIN, ISO ve POPS için VCD dosyaları. Birden fazla BIN dosyası olan bir oyun tek öğe olarak görünür.

- Başlık ve bölge, diskteki başlık kimliğinden belirlenir. Kapak ve oyun verileri psxdatacenter.com sitesinden gelir ve daha sonrası için saklanır.
- Büyük düğme, oyunu bir emülatörle başlatır. İlk seferinde programı siz seçersiniz, örneğin DuckStation. Sonradan **Emülatörler** sayfasında değiştirebilirsiniz.
- **Diğer işlemler** oyunu dönüştürür, web sayfasını gösterir, dosyaları kopyalar ve PSX DVR için bir proje oluşturur.
- Bir diskin alışılmış yerinde başlık kimliği yoksa **Kimliği tüm dosyada ara** görüntünün tamamını okur.

## Araçlar

### BIN/CUE dönüştürücü

| İşlem | Sonuç |
| --- | --- |
| İzleri ISO ve WAV'a dönüştür | Her iz için ayrı bir dosya: veriler ISO, sesler WAV olarak |
| Tek bir BIN dosyasında birleştir | Tüm izleri içeren tek bir BIN dosyası ve yeni bir CUE dosyası |
| İzlere böl | Her iz için bir BIN dosyası ve yeni bir CUE dosyası |
| TOC oluştur | PS4 için PS1 paketlerinin, müzik izleri olan oyunlarda ihtiyaç duyduğu TOC dosyası |

CUE dosyalarını seçin, BIN dosyaları bunlar üzerinden bulunur. CUE dosyası olmayan bir BIN dosyası, tek bir veri izi sayılır. Klasör seçilmezse yeni dosyalar kaynağın yanına yazılır.

### POPS dönüştürücü

PS2 ve PSX'teki PS1 emülatörü POPS'un biçimi olan VCD dosyalarını oluşturur ve bunları yeniden BIN ve CUE dosyalarına dönüştürür.

| Seçenek | Ne için kullanılır |
| --- | --- |
| İzlerin başlangıcı | Müziği çok erken veya çok geç çalan oyunlar |
| Video modunu NTSC yap ve görüntüyü kaydır (vmode) | Görüntüsü kaymış veya siyah olan PAL oyunları |
| Hileleri etkinleştir (trainer) | Bilinen üç sürümdeki gizli test menüsü |

Sabit diskteki POPS, `IMAGE0.VCD` dosya adını gerektirir. POPStarter her adı kabul eder.

### Diğer araçlar

- **Hafıza kartları**, PS3 hafıza kartı adaptöründeki bir PS1 kartını görüntü olarak kaydeder, bkz. [PS2](PS2.md#hafıza-kartları).
- **PS Classics paketleri**, PS4 veya PS5 için bir paket oluşturur, bkz. [Tüm konsollar için araçlar](Tools-for-all-consoles.md#ps-classics-paketleri).
- **Disk yazma**, bir görüntüyü CD-R'ye yazar, bkz. [Tüm konsollar için araçlar](Tools-for-all-consoles.md#disk-yazma).
