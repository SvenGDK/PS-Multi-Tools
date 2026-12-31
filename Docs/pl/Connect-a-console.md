<!-- This guide comes from Translations/Guides/pl.po. Change its texts there, see Docs/Translations.md. -->

# Łączenie z konsolą

Komputer i konsola muszą być w tej samej sieci. Wpisz raz adres IP konsoli na stronie **Ustawienia > Adresy konsol**. Używają go wszystkie narzędzia.

Adres znajdziesz na konsoli:

| Konsola | Menu |
| --- | --- |
| PS3 | Ustawienia > Ustawienia sieci > Lista ustawień i stanu połączenia |
| PS4 | Ustawienia > Sieć > Wyświetl stan połączenia |
| PS5 | Ustawienia > Sieć > Stan połączenia > Wyświetl stan połączenia |

Przypisz konsoli stały adres w routerze, w przeciwnym razie może się on zmienić po ponownym uruchomieniu.

Narzędzie [Znajdź konsole](Tools-for-all-consoles.md#znajdź-konsole) przeszukuje sieć i wpisuje adres za ciebie.

## Usługi na konsoli

Konsola odpowiada tylko wtedy, gdy działa na niej usługa. Te usługi należą do custom firmware (CFW) lub do payloadów.

### PS3

| Usługa | Port | Udostępniana przez |
| --- | --- | --- |
| FTP | 21 | webMAN MOD, multiMAN, IRISMAN |
| Interfejs WWW | 80 | webMAN MOD |

### PS4

| Usługa | Port | Udostępniana przez |
| --- | --- | --- |
| Odbiornik payloadów | 9090 | GoldHEN (BinLoader Server). Kończy działanie po każdym payloadzie i trzeba go wtedy włączyć ponownie |
| Odbiornik payloadów | 9020, 9021 | Hosty exploitów, loader ELF |
| FTP | 2121 | GoldHEN |
| Instalator pakietów | 12800 | Remote Package Installer |

### PS5

| Usługa | Port | Udostępniana przez |
| --- | --- | --- |
| Loader ELF | 9020, 9021 | Exploit, elfldr |
| FTP | 1337 | etaHEN, FTPS5 |
| FTP | 2121 | ftpsrv |
| Dziennik jądra | 3232, 9081 | klogsrv, etaHEN |
| Instalator pakietów | 9090, 12800 | etaHEN |
| Instalator pakietów | 12800 | Odbiornik pkg-sender |
| Instalator pakietów | 9040 | ezRemote |
| Interfejs WWW | 8080 | websrv |
| Powłoka | 2323 | shsrv |
| Menedżer payloadów | 8084 | Payload Manager |

Narzędzie **Sprawdzanie portów** na stronie PS5 pokazuje, które z nich odpowiadają.

## Kolejność na PS5

1. Uruchom exploit dla swojego firmware'u. Łącza znajdziesz na karcie **Poradniki**.
2. Wyślij loader ELF lub etaHEN, jeśli exploit sam nie uruchamia loadera.
3. Wyślij `ftpsrv` lub etaHEN, zanim użyjesz narzędzia, które potrzebuje FTP.
4. Otwórz narzędzie w PS Multi Tools.

Payloady są na karcie **Pobieranie**. Wysyła je narzędzie **Wysyłanie payloadów**.

## Usługi na komputerze

Niektóre funkcje działają w drugą stronę, czyli konsola łączy się z komputerem:

| Funkcja | Port na komputerze |
| --- | --- |
| Serwer sieciowy PS3 (ps3netsrv) | 38008 |
| Wysyłanie PKG | 19397 oraz 19398 przy instalacji przez GoldHEN. Pierwszy możesz zmienić na stronie narzędzia |

Zapora musi zezwalać na te połączenia. Windows pyta o to przy pierwszym uruchomieniu usługi, wybierz wtedy sieci prywatne. W systemie Linux zezwól na port, na przykład poleceniem `sudo ufw allow 38008/tcp`.

## Konsola nie odpowiada

1. Sprawdź, czy usługa działa. Po ponownym uruchomieniu konsoli usługę trzeba włączyć jeszcze raz.
2. Sprawdź adres IP na konsoli. Mógł się zmienić.
3. Otwórz **Sprawdzanie portów** dla PS5 lub interfejs WWW webMAN MOD dla PS3.
4. Tryb spoczynku wyłącza usługi sieciowe.
5. W macOS zezwól programowi PS Multi Tools na dostęp w menu Ustawienia systemowe > Prywatność i ochrona > Sieć lokalna. Na iPhonie i iPadzie zrób to w menu Ustawienia > Prywatność i ochrona > Sieć lokalna.
6. VPN na komputerze, telefonie lub tablecie może ukrywać sieć domową. Wyłącz go na próbę.
