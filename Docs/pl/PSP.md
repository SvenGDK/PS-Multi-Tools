<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# PSP

## Biblioteka

Dodaj folder z obrazami płyt (`.iso`, `.cso`, `.zso`), wypakowanymi płytami, programami homebrew (`EBOOT.PBP`) lub pakietami. Biblioteka pokazuje ikonę, tło, muzykę, wersję i wymagany firmware.

Duży przycisk uruchamia grę w emulatorze. Za pierwszym razem wybierasz program, zwykle PPSSPP. Później zmienisz go na stronie **Emulatory**.

## Narzędzia

### Konwerter CSO

Kompresuje obrazy płyt i rozpakowuje je z powrotem.

| Opcja | Znaczenie |
| --- | --- |
| CSO | Działa z każdym custom firmware (CFW) i emulatorem |
| ZSO | Wczytuje się szybciej, wymaga nowszego custom firmware (CFW) lub PPSSPP |
| Stopień kompresji | 1 jest szybki, 9 daje najmniejszy plik |
| Rozmiar bloku | 2 KB działa wszędzie. Większe bloki dają mniejsze pliki, ale nie każdy program je odczytuje |

Rozpakować można pliki CSO, ZSO i DAX.

### Pakowanie PBP

- **Rozpakuj PBP** zapisuje części pliku `EBOOT.PBP`: PARAM.SFO, ikonę, tło, dźwięk i dane programu.
- **Zbuduj PBP** tworzy plik PBP z pojedynczych plików. Potrzebny jest tylko PARAM.SFO, puste pola są pomijane.

### Konwerter PBP i ISO

Pakuje obraz płyty w podpisany `EBOOT.PBP` i wypakowuje obraz z takiego pliku. Konwersja używa programu IsoPbpConverter i działa tylko w systemie Windows.
