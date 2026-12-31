<!-- This guide comes from Translations/Guides/tr.po. Change its texts there, see Docs/Translations.md. -->

# İndirmeler

Bir konsolun **İndirmeler** sekmesi; homebrew uygulamalarını, payload'ları, exploit'leri, firmware dosyalarını ve bilgisayar programlarını listeler.

| Sütun | Anlamı |
| --- | --- |
| Ad | Ad, geliştirici ve kısa bir not |
| Kategori | Filtre düğmesi olarak da kullanılabilir |
| Sürüm ve kaynak | GitHub, Sony, RetroArch veya Yansı sunucu |
| Boyut | Bilinen sürümün boyutu |
| Ok | Projenin sayfasını açar |

**İndir** düğmesi indirmeyi hemen başlatır. İlerlemeyi **İşlemler** sayfasında görürsünüz. Bir arşiv indirildiğinde çıkan mesaj, arşivi ayıklamayı önerir.

## Hangi sürüm indirilir

- **GitHub**: Program, dosyayı içeren en yeni sürümü arar. GitHub'a ulaşılamazsa listedeki sürümü indirir.
- **Sony**: “En yeni sistem yazılımı”, konsolun kendisinin de kullandığı güncelleme listesini okur ve dosyayı Sony'den indirir.
- **Yansı sunucu**: Eski firmware sürümleri ve resmî sayfası olmayan dosyalar geliştiricinin sunucusundan gelir.

Sunucu destekliyorsa indirmeler bir kesintiden sonra devam eder. GitHub'dan gelen dosyalar SHA-256 değerleriyle kontrol edilir.

## Firmware

Firmware dosyalarının adı her sunucuda aynıdır. Program bunları sürümleriyle kaydeder, örneğin `PS4UPDATE 9.00 recovery.PUP`. Dosyayı bir USB sürücüsüne kopyalamadan önce yeniden adlandırın:

| Konsol | Sürücüdeki klasör | Dosya adı |
| --- | --- | --- |
| PS3 | `PS3/UPDATE` | `PS3UPDAT.PUP` |
| PS4 | `PS4/UPDATE` | `PS4UPDATE.PUP` |
| PS5 | `PS5/UPDATE` | `PS5UPDATE.PUP` |

Daha yeni bir firmware kurarsanız homebrew çalıştırma olanağını kaybedebilirsiniz. Güncellemeden önce exploit'inizin hangi firmware sürümünü desteklediğini kontrol edin.

## Kendi sunucunuz

Aynı klasörleri içeren kendi yansı sunucunuzu işletiyorsanız adresini ayarlarda **İndirmeler** altında girin.
