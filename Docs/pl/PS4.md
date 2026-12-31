<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# PS4

## Biblioteka

Dodaj folder z pakietami (`.pkg`) lub wypakowanymi aplikacjami. Filtry rozdzielają gry, aktualizacje i dodatki.

- Duży przycisk wypakowuje pakiet lub uruchamia wypakowaną grę w emulatorze.
- **Dane ze sklepu** pokazują wpis w PlayStation Store.
- **Więcej akcji** zawiera informacje o pakiecie, edytor PARAM.SFO, kopiowanie, zmianę nazwy i pozostałe funkcje dla tej pozycji.
- Program odtwarza muzykę tytułową zaznaczonej gry, jeśli gra ją ma.

## Narzędzia

### Wypakowywanie pakietów PS4

Wypakowuje pliki z fałszywych pakietów. Oficjalny pakiet wymaga 32 znaków kodu dostępu, z którym został utworzony. Jeśli nie wybierzesz folderu docelowego, pliki trafią do folderu obok pakietu.

| Układ folderów | Wynik |
| --- | --- |
| Jeden folder | Pliki w takim układzie, jakiego używa PS4, z `sce_sys` w środku. Odczytują go emulatory i biblioteka |
| Image0 i Sc0 | Pliki programu i pliki systemowe w osobnych folderach, tak jak zapisuje je narzędzie Sony |

### Pakiety PS Classics

Tworzy pakiet z własnej gry PS1, PS2 lub PSP. Zobacz [Narzędzia dla wszystkich konsol](Tools-for-all-consoles.md#pakiety-ps-classics).

### PPPwn

Uruchamia exploit sieciowy PPPwn dla firmware'u od 7.50 do 11.00.

1. Połącz PS4 z tym komputerem kablem sieciowym, bezpośrednio lub przez przełącznik sieciowy.
2. Wybierz kartę sieciową Ethernet i firmware PS4.
3. Naciśnij **Uruchom PPPwn**.
4. Otwórz na PS4 Ustawienia > Sieć > Skonfiguruj połączenie internetowe > Użyj kabla sieciowego > Niestandardowe > PPPoE. Wpisz dowolną nazwę użytkownika i hasło, a potem przetestuj połączenie.

Windows potrzebuje sterownika [Npcap](https://npcap.com/#download). Gdy go brakuje, strona otwiera pobieranie. W systemach Linux i macOS uruchom w tym celu PS Multi Tools z uprawnieniami administratora. W systemie FreeBSD ta funkcja nie działa.

Włącz **Ponawiaj do skutku**, jeśli pierwsze próby się nie udają. Przy pierwszym uruchomieniu GoldHEN musi być na dysku USB. Przyciski na końcu strony kopiują go lub pobierają.

### Zapis obrazu na dysk USB

Zapisuje obraz, na przykład `exfathax.img`, na dysku USB i porównuje wynik z obrazem.

- Na liście są tylko wymienne dyski USB. Dyski twarde, SSD i dysk działającego systemu nigdy się na niej nie pojawiają.
- Cała zawartość dysku zostanie wymazana. Pytanie podaje nazwę dysku i jego rozmiar.
- Prośba o uprawnienia administratora pojawia się przy rozpoczęciu zapisu.

### Rozpakowywanie PUP

Rozkłada na części odszyfrowany plik aktualizacji (`.PUP.dec` lub `.PUP`) PS4 lub PS5. Plik trzeba najpierw odszyfrować na konsoli.

### Dane ze sklepu

Pokazuje tytuł, opis, cenę i grafikę produktu na podstawie jego ID zawartości. Wybierz sklep regionu, do którego należy produkt.

## Konsola

Karta **Konsola** zawiera [Wysyłanie PKG](PS5.md#wysyłanie-pkg), [Wysyłanie payloadów](PS5.md#wysyłanie-payloadów), [Przeglądarkę FTP](Tools-for-all-consoles.md#przeglądarka-ftp) oraz [Zrzuty ekranu i filmy](Tools-for-all-consoles.md#zrzuty-ekranu-i-filmy). Usługi dla nich wszystkich zapewnia GoldHEN, zobacz [Łączenie z konsolą](Connect-a-console.md).
