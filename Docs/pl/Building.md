<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Kompilacja

## Wymagania

- [.NET 10 SDK](https://dotnet.microsoft.com/download) lub nowszy
- PowerShell 7.4 lub nowszy do skryptu wydania
- Visual Studio z pakietem roboczym „Programowanie aplikacji klasycznych w języku C++”, tylko dla `PSMT-Update.exe`
- Android SDK, tylko dla aplikacji na Androida. Instaluje go [Android Studio](https://developer.android.com/studio). Kompilacja sama pobiera potrzebną platformę i narzędzia. Wyszukuje też lub pobiera właściwą wersję Javy
- Mac z Xcode 26 lub nowszym, tylko dla aplikacji na iPhone'a i iPada

## Projekty

| Folder | Zawartość |
| --- | --- |
| `PSMultiTools` | Program: okno, motywy, strony |
| `PSMultiTools.Core` | Formaty plików, połączenia z konsolami, skanery bibliotek, pobieranie, ustawienia. Nie korzysta z interfejsu użytkownika |
| `PSMultiTools.Updater` | `PSMT-Update.exe`, który aktualizuje wersje starsze niż 17 w systemie Windows |
| `PSMultiTools.Android` | Aplikacja na Androida, zobacz [Aplikacja na Androida](#aplikacja-na-androida) |
| `PSMultiTools.iOS` | Aplikacja na iPhone'a i iPada, zobacz [Aplikacja na iOS](#aplikacja-na-ios) |
| `Libraries/Managed` | LibOrbisPkg i LibProsperoPkg, skompilowane z publicznego kodu źródłowego |
| `Tools`, `Libraries`, `Drivers` | Programy zewnętrzne z bibliotekami i sterownikami, jeden folder na system. `Tools/Common` jest dla wszystkich systemów |
| `Translations` | Teksty programu i poradników we wszystkich językach, zobacz [Tłumaczenia](Translations.md) |
| `www` | Strona internetowa [psmulti.tools](https://psmulti.tools), zobacz `www/README.md` |
| `Build` | Skrypty wydania oraz pliki dla systemów macOS i Linux |
| `Build/MacSignature` | Podpisuje wydanie dla macOS. Nie potrzebuje Maca |
| `Build/Translations` | Zapisuje teksty programu, aplikacji i poradników w plikach dla tłumaczy, sprawdza je i tworzy przetłumaczone poradniki |
| `Build/Website` | Umieszcza nazwy i opisy narzędzi na stronie internetowej |
| `Build/Emulators.ps1`, `Build/Emulators.sh` | Pakują emulatory do wydania |
| `Build/macOS/Tools` | Skrypt i zmiany dla `fwpkg`, `pkg2zip` i `rcomage` w wersji dla macOS |
| `Installers` | Skrypty, które instalują potrzebne pakiety w systemach Linux i FreeBSD |
| `.github/workflows` | Publikują stronę internetową i udostępniają nowe wydanie zainstalowanym programom, zobacz [Publikowanie wersji](#publikowanie-wersji) |

Każda konsola ma własny folder w `PSMultiTools/Features`. Klasa modułu rejestruje tam bibliotekę, narzędzia i ich strony.
Wszystkie kolory pochodzą z `PSMultiTools/Theme/Palettes.axaml`.

## Kompilacja i uruchomienie

```
dotnet build
dotnet run --project PSMultiTools
```

Kompilacja kopiuje programy zewnętrzne dla twojego systemu do folderu wyjściowego. `-p:CopyTools=false` pomija ten krok.

## Aplikacja na Androida

Aplikacja używa Kotlina i Jetpack Compose. Otwórz folder `PSMultiTools.Android` w Android Studio albo skompiluj aplikację w wierszu poleceń i uruchom ją na podłączonym urządzeniu:

```
cd PSMultiTools.Android
./gradlew :app:installDebug
```

| Folder | Zawartość |
| --- | --- |
| `core` | Formaty plików, połączenia z konsolami, pobieranie i ustawienia narzędzi. Nie używa Androida, więc testy tej części działają na komputerze |
| `app` | Strony, zapisywanie danych, powiadomienia i wszystko inne, co wymaga Androida |
| `buildSrc` | Przejmuje teksty, ikony, kolory, grafiki, licencje i listę plików do pobrania z plików wersji na komputer |

Aplikacja i wersja na komputer korzystają z tych samych plików. Nowe tłumaczenie, ikonę lub plik do pobrania dodajesz tylko raz. Aplikacja bierze też numer wersji z `Directory.Build.props`.

| Polecenie | Działanie |
| --- | --- |
| `./gradlew :core:test` | Uruchamia testy formatów plików i połączeń |
| `./gradlew :app:connectedDebugAndroidTest` | Uruchamia na podłączonym urządzeniu testy zapisywania danych, baz danych, grafik i stron. Potem Gradle usuwa z niego wersję debug |
| `./gradlew :app:lintRelease` | Sprawdza aplikację pod kątem błędów |
| `./gradlew :app:assembleRelease -PtestSigning` | Kompiluje wersję wydania z kluczem testowym dla twoich własnych urządzeń |

Wersja debug ma nazwę `com.psmultitools.debug`, więc może być na urządzeniu obok wersji wydania `com.psmultitools`.

### Klucz podpisywania

Android instaluje aktualizację tylko wtedy, gdy ma ona ten sam podpis co zainstalowana wersja. Utwórz jeden klucz dla wszystkich wersji i przechowuj jego kopię w bezpiecznym miejscu. Bez tego klucza nie zaktualizujesz już aplikacji.

```
keytool -genkeypair -v -keystore psmultitools.jks -alias psmultitools -keyalg RSA -keysize 4096 -validity 10000
```

Umieść plik w `PSMultiTools.Android` i utwórz obok niego `keystore.properties`. git ignoruje oba pliki:

```
storeFile=psmultitools.jks
storePassword=...
keyAlias=psmultitools
keyPassword=...
```

## Aplikacja na iOS

Aplikacja na iPhone'a i iPada używa języka Swift i SwiftUI, bez pakietów innych deweloperów. Otwórz `PSMultiTools.iOS/PSMultiTools.xcodeproj` w Xcode, wybierz symulator obok schematu `PSMultiTools` i naciśnij **Run**.

Na twoim własnym urządzeniu aplikacja potrzebuje twojego podpisu. Wystarczy bezpłatne konto Apple:

1. Zaloguj się na swoje konto Apple w ustawieniach Xcode.
2. Zaznacz projekt, a potem target `PSMultiTools` i **Signing & Capabilities**. Wybierz swój zespół i wpisz własny identyfikator pakietu (bundle identifier), na przykład `com.example.psmultitools`.
3. Podłącz urządzenie, wybierz je obok schematu i naciśnij **Run**.
4. Zaufaj swojemu kontu na urządzeniu i włącz tryb dewelopera, zobacz [Pierwsze uruchomienie](Installation.md#pierwsze-uruchomienie).

| Folder | Zawartość |
| --- | --- |
| `Core` | Formaty plików, połączenia z konsolami, biblioteka i pobieranie. Nie korzysta z interfejsu użytkownika, więc testy z `CoreTests` działają na Macu |
| `App` | Strony, ustawienia, zapisywanie danych, praca w tle i wszystko inne, co wymaga iOS |
| `UITests` | Testy, które używają aplikacji tak jak człowiek |
| `Scripts` | `prepare.sh` przejmuje teksty, ikony, kolory, grafiki, licencje i dane z plików wersji na komputer. Xcode uruchamia go przed każdą kompilacją |

Aplikacja korzysta z tych samych plików co wersja na komputer i aplikacja na Androida. Numer wersji też bierze z `Directory.Build.props`.

| Polecenie | Działanie |
| --- | --- |
| `swift test` w `PSMultiTools.iOS` | Uruchamia na Macu testy formatów plików i połączeń. Tylko to polecenie potrzebuje `Package.swift` |
| **Product > Test** w Xcode | Uruchamia testy interfejsu użytkownika w wybranym symulatorze lub na wybranym urządzeniu. Schemat to `PSMultiTools` |
| `./Build/iOS.sh` | Uruchamia testy `Core` i tworzy plik wydania `artifacts/release/PS-Multi-Tools-<version>-ios.ipa` |

Plik wydania nie ma podpisu. Użytkownicy podpisują go własnym kontem Apple, gdy [instalują aplikację](Installation.md#iphone-i-ipad).

| Opcja skryptu `Build/iOS.sh` | Działanie |
| --- | --- |
| `--lists <folder>` | Dodaje do aplikacji `ps1ids.txt`, `ps2ids.txt` i `dkeydb.html` z tego folderu |
| `--output <folder>` | Zapisuje plik wydania w innym folderze |
| `--no-tests` | Nie uruchamia testów |

## Wydanie

```
./Build/Publish.ps1
```

Skrypt tworzy w folderze `artifacts`:

- jeden folder na system, z programem gotowym do uruchomienia
- `packages` z pakietami aktualizacji, aplikacjami `AndroidUpdate.apk` i `iOSUpdate.ipa`, ich wartościami SHA-256 w `LatestBuild.json` oraz `PSMT-Update.exe`

Najpierw sprawdza tłumaczenia i zatrzymuje się, gdy któregoś brakuje. Dla aplikacji na Androida potrzebuje [klucza podpisywania](#klucz-podpisywania). Aplikację na iOS można skompilować tylko na Macu: uruchom tam `./Build/iOS.sh` i podaj jej plik w opcji `-IosPackage`.

Wydanie dla macOS otrzymuje podpis bez certyfikatu. Obejmuje on wszystkie pliki, więc macOS pyta użytkownika, zamiast uznać program za uszkodzony. Dlatego w `Contents/MacOS` mogą być tylko programy. Wszystko inne jest w `Contents/Resources`, a dowiązania sprawiają, że pozostaje dostępne w zwykłym miejscu. Z certyfikatem dewelopera Apple możesz ponownie podpisać `PSMultiTools.app` i przekazać go Apple do sprawdzenia. Wtedy pytanie w ogóle się nie pojawia.

| Opcja | Działanie |
| --- | --- |
| `-Targets win-x64` | Kompiluje tylko podane systemy. `android` i `ios` to aplikacje |
| `-IosPackage <file>` | Plik `.ipa`, który `Build/iOS.sh` utworzył na Macu. Gdy uruchomisz skrypt na Macu, sam skompiluje on aplikację |
| `-DataFolder <folder>` | Dodaje pliki, które nie są częścią repozytorium, i tworzy w `artifacts/release` pełne wydania, dla macOS jako `PSMultiTools.app`. Aplikacje to `PS-Multi-Tools-<version>-android.apk` i `PS-Multi-Tools-<version>-ios.ipa` w tym samym folderze |
| `-PackageAddress <address>` | Folder w internecie, z którego zainstalowane programy pobierają pakiety. Bez tej opcji pakiety pochodzą z repozytorium. Zobacz [Publikowanie wersji](#publikowanie-wersji) |
| `-UpdateRepository` | Kopiuje pakiety do głównego folderu repozytorium, dla wersji, których nie ma w wydaniu na GitHubie |
| `-Notes "..."` | Krótki tekst o wersji |

Numer wersji jest w `Directory.Build.props`.

### Publikowanie wersji

Pakiety wersji 17.1.0 i nowszych są w wydaniu na GitHubie, a nie w repozytorium, ponieważ każda wersja pozostawiałaby w jego historii ponad 400 MB.

1. Ustaw numer wersji w `Directory.Build.props` i uruchom `dotnet run --project Build/Website`.
2. Uruchom na Macu `./Build/iOS.sh --lists <folder>`.
3. Uruchom skrypt wydania z adresem nowego wydania:

   ```
   ./Build/Publish.ps1 -DataFolder <folder> -IosPackage <file> -PackageAddress https://github.com/SvenGDK/PS-Multi-Tools/releases/download/v17.1.0
   ```

4. Utwórz na GitHubie wydanie jako **draft** (wersję roboczą), z tagiem `v17.1.0`. Prześlij pliki z `artifacts/release` i `artifacts/packages`. `FreeBSDUpdate.zip`, `LatestBuild.txt` i `PSMT-Update.exe` są tylko dla wersji starszych niż 17 i do niego nie należą.
5. Opublikuj wydanie, gdy są w nim wszystkie pliki.

Po opublikowaniu aktualizacja staje się dostępna. Zainstalowane programy sprawdzają `LatestBuild.json` w gałęzi `main`. Workflow **Update** pobiera ten plik z opublikowanego wydania, sprawdza, czy są w nim wszystkie pakiety i czy mają właściwy rozmiar, a potem zapisuje go w `main`. Od tej chwili każda wersja 17 proponuje nową. Wersja robocza (draft) i wydanie wstępne (pre-release) niczego nie zmieniają. Uruchamia się też workflow **Website**, dzięki czemu strona pobierania pokazuje nowe pliki.

Wersje starsze niż 17 pobierają `PSMT-Update.exe` lub `PSMTUpdate.sh` z repozytorium. Oba instalują wersję podaną w `LatestBuild.json`. Starsza kopia tych dwóch plików używa zamiast tego pakietów z repozytorium. Pozostają one w wersji 17.0.0, która potem znajduje najnowszą.

### Pliki do pełnych wydań

Niektóre funkcje potrzebują plików, które nie są częścią repozytorium, ponieważ należą do innych deweloperów lub są bardzo duże. Umieść je w folderze danych i uruchom skrypt z opcją `-DataFolder`. Podfolder `Common` jest dla wszystkich systemów, a `Windows`, `Linux` i `macOS` dla jednego z nich. W środku pliki mają to samo miejsce co w `Tools`:

| Plik lub folder | Funkcja |
| --- | --- |
| `ps1ids.txt`, `ps2ids.txt` | Tytuły gier PS1 i PS2 |
| `libcrypt.txt` | Pakiety PS Classics dla europejskich gier PS1 |
| `dkeydb.html` | Klucze płyt dla obrazów PS3, nazwy z bazy danych Redump |
| `KRYPTO.KHN`, `KRYPTO(CEX).KHN`, `KRYPTO(All).KHN` | Pakowanie do KELF, projekty dla PSX |
| `EXECUTE.KELF`, `OPL-Launcher.elf`, `POPSTARTER.KELF` | Projekty dla PSX |
| `PS2/FMCB` | Instalowanie FreeMcBoot na karcie pamięci |
| `PS4/emus`, `PS4/ps2-configs`, `PS4/lua_include` | Pakiety PS Classics |
| `PS4/stage1`, `PS4/stage2`, `PS4/goldhen.bin` | PPPwn |
| `PS5/spoof.elf` | Informacje o konsoli i szybkie akcje |
| `NPXS40169`, `NPXS20102` | Instalator przeglądarki |

Brak pliku wpływa tylko na funkcję, która go potrzebuje. Strona podaje nazwę pliku i folder.

Aplikacje biorą `ps1ids.txt`, `ps2ids.txt` i `dkeydb.html` z podfolderu `Common`. Dla aplikacji na iOS podaj ten podfolder w opcji `--lists` skryptu `Build/iOS.sh`. W aplikacji bez tych plików użytkownicy dodają własne w ustawieniach.

### Emulatory

Emulatory nie są częścią programu. Te skrypty pobierają najnowsze ze stron ich projektów, sprawdzają je i tworzą w `artifacts/release` jedno archiwum na system:

```
./Build/Emulators.ps1
./Build/Emulators.sh
```

Pierwszy tworzy archiwa dla systemów Windows i Linux, drugi archiwa dla macOS i potrzebuje do tego Maca. Prześlij archiwa razem z wydaniem. Strona internetowa proponuje je, gdy ich nazwy zawierają `Emulators` i kończą się tak jak pliki programu, na przykład `Emulators-win-x64.zip`.

## Adres serwera pobierania

Niektóre starsze pliki nie mają oficjalnej strony. Program pobiera je z serwera autora. Adres tego serwera nie jest częścią kodu źródłowego. Kompilacja wydania programu i aplikacji odczytuje go z `PSMultiTools.Core/Data/mirror.txt`, czyli z pliku z jednym wierszem, który git ignoruje. Bez tego pliku program i aplikacje też działają, a adres możesz wpisać w ustawieniach.
