<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Kitaplık

Disk görüntüleri (`.iso`, `.cso`, `.zso`), ayıklanmış diskler, homebrew uygulamaları (`EBOOT.PBP`) veya paketler içeren bir klasör ekleyin. Kitaplıkta simge, arka plan, müzik, sürüm ve gereken firmware sürümü bulunur.

Büyük düğme, oyunu bir emülatörle başlatır. İlk seferinde programı siz seçersiniz, genellikle PPSSPP. Sonradan **Emülatörler** sayfasında değiştirebilirsiniz.

## Araçlar

### CSO dönüştürücü

Disk görüntülerini sıkıştırır ve yeniden açar.

| Seçenek | Anlamı |
| --- | --- |
| CSO | Her özel firmware ve emülatörle çalışır |
| ZSO | Daha hızlı yüklenir, daha yeni bir özel firmware veya PPSSPP gerektirir |
| Sıkıştırma düzeyi | 1 hızlıdır, 9 en küçük dosyayı verir |
| Blok boyutu | 2 KB her yerde çalışır. Daha büyük bloklar daha küçük dosyalar verir ancak bunları her program okumaz |

Açma işlemi CSO, ZSO ve DAX dosyalarını okur.

### PBP paketleyici

- **PBP ayıkla**, bir `EBOOT.PBP` dosyasının parçalarını kaydeder: PARAM.SFO, simge, arka plan, ses ve program verileri.
- **PBP oluştur**, tek tek dosyalardan bir PBP dosyası oluşturur. Yalnızca PARAM.SFO gerekir, boş alanlar atlanır.

### PBP ve ISO dönüştürücü

Bir disk görüntüsünü imzalı bir `EBOOT.PBP` dosyasına paketler ve görüntüyü böyle bir dosyadan geri alır. Dönüştürme, IsoPbpConverter programını kullanır ve yalnızca Windows'ta çalışır.
