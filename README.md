# Debian 13 (Trixie, armhf) + Phosh dla Samsung Galaxy Tab E 9.6 (SM-T561 / SM-T560)

Zoptymalizowany, lekki **Debian 13 (`trixie`, `armhf`) + Phosh** na głównym jądrze **Linux 7.3.1** (patche `0001`–`0132`) dla tabletu **Samsung Galaxy Tab E 9.6 3G (SM-T561, `gtel3g`)** oraz **Wi-Fi (SM-T560, `gtelwifi`)**, uruchamiany bezpośrednio z wewnętrznej pamięci **eMMC** (`PARTLABEL=userdata`, ~5,4 GiB) — bez ruszania bootloadera, EFS i TWRP.

> Fork projektu [denizkoekden/gtelwifi-mainline](https://github.com/denizkoekden/gtelwifi-mainline) oczyszczony wyłącznie pod **Debiana 13 + Phosh** na głównym jądrze Linux 7.3.1, z optymalizacjami pod 1,5 GB RAM / 8 GB eMMC / Mali-400 MP2 oraz dedykowanymi narzędziami dla Tab E.
>
> *Dotyczy wersji międzynarodowych na procesorze Spreadtrum/Unisoc SC7730SE (SM-T561 i SM-T560). Model SM-T560NU na Snapdragonie 410 wymaga innego portu.*

---

## Co działa

- **CPU 4× Cortex-A7 z OC do 1,61 GHz** (domyślnie `1612 MHz`, łatwy powrót do fabrycznych `1300 MHz`), chłodzenie/throttling termiczny.
- **Grafika GPU Mali-400 MP2 (`lima`)** — OpenGL 2.1 / OpenGL ES 2.0, natywny Wayland (`phoc` w skali `1`, bez animacji, tekst `1.15`), **Qt5/Qt6 Wayland** oraz **XWayland** (działają starsze gry i programy X11, np. Minetest, GIMP).
- **eMMC 8 GB w trybie DDR52** (~57 MB/s odczyt, ~21 MB/s zapis) + `mq-deadline`, `commit=60,lazytime`, `/tmp` w RAM (256 MB), `journald` w RAM i cotygodniowy `fstrim.timer`.
- **RAM 1,5 GB zoptymalizowany pod 10-letni sprzęt:** ZRAM **150% `zstd`** (~2,2 GB skompresowanego swapu w RAM) + **EarlyOOM** (chroni przed zawieszaniem).
- **Wi-Fi i Bluetooth (BCM43430A1):** automatyczne `Power save: off` + region `PL` (~2,3 MB/s), Bluetooth A2DP/HID (słuchawki, klawiatura, mysz, pad).
- **USB OTG (Dual-Role Host + Device):** automatyczne przełączanie przez `SM5504` MUIC + przetwornica **5 V / 500 mA VBUS** z `SMB358` — działają myszki/klawiatury USB HID, pendrive'y (FAT32 / exFAT / ext4 / NTFS3), konwertery USB-Serial, karty sieciowe USB i USB Audio; po odpięciu OTG wraca tryb Device (USB NCM) i szybkie ładowanie do **1,8 A**.
- **Audio:** głośnik (bez trzasków), słuchawki z detekcją jacka, wbudowany mikrofon (PipeWire + UCM2).
- **Obie kamery:** tylna 5 MP z automatycznym autofocusem (`s5k4ecgx`, tryb płynnego podglądu `800×480 @ 15–30 fps`) oraz przednia 2 MP (`sr200pc20m`) + dedykowana apka **[Aparat (GLES2)](debian/gtel3g-camera)** z akceleracją Mali-400, autoobrotem z akcelerometru i zapisem JPEG do `~/Obrazy/`.
- **Klawisze fizyczne** przez **[gtel3g-navkeys](debian/gtel3g-navkeys)** (natywne `wtype`):
  - **Środkowy (Home):** krótkie → Pulpit / Overview (`Super`), długie (~0,5 s) → wysuń/schowaj klawiaturę ekranową.
  - **Lewy (Ostatnie):** krótkie → przełącz ostatnią aplikację (`Alt+Tab`), długie → podgląd otwartych aplikacji (`Super`).
  - **Prawy (Wstecz):** krótkie → `Esc` (w przeglądarkach działa natywne `XF86Back`), długie → `Alt+←`.
- **Własny sklep [Aplikacje Tab E](debian/gtel3g-apps):** ~120 wyselekcjonowanych, lekkich aplikacji i gier pod ARMv7 / Mali-400 (w tym zakładka **⭐ Polecane**, instalator **KOReader `.deb armhf`** z GitHuba jednym kliknięciem, aktualizacje i czyszczenie eMMC).
- **Czytnik kart microSD** (FAT32 / exFAT / ext4), **akcelerometr** (autoobrót), regulacja podświetlenia, ładowanie SMB358 + SM5504 MUIC (do 1,8 A), wskaźnik baterii, normalne wyłączanie przez PMIC.
- **SSH po Wi-Fi oraz awaryjna sieć USB NCM (`10.55.0.1`)**.
- **Firefox ESR + `mpv` + `yt-dlp`** dostrojone pod płynny YouTube **720p H.264** (bez ciężkiego AV1/VP9, bez mielenia eMMC cache'em dyskowym).

### Czego jeszcze brakuje (ograniczenia jądra/sprzętu)

- Brak głębokiego uśpienia klastra CPU (~85 mA w czuwaniu — na noc lepiej wyłączać tablet).
- Brak sprzętowego dekodowania wideo (VSP) i GPS poza Androidem.
- Architektura 32-bit `armhf` i GPU **OpenGL ES 2.0** (aplikacje wymagające GLES 3 / Vulkana lub 64-bit nie zadziałają lub użyją CPU).

---

## 1. Budowanie systemu w Windows 11 + WSL2 (Ubuntu 24.04)

- **Wymagane miejsce w WSL2:** ~5–6 GB
- **Czas budowania:** ~10–15 minut (sam kernel `--kernel-only` z cache: ~1–2 min)

W terminalu **WSL2 (Ubuntu 24.04)**:

```bash
sudo apt-get update
sudo apt-get install -y \
  android-sdk-libsparse-utils bc bison build-essential cpio curl \
  debootstrap e2fsprogs flex gcc-arm-linux-gnueabihf git kmod libelf-dev \
  libssl-dev python3 qemu-user-static rsync unzip xz-utils

git clone -b gtel3g-optimize https://github.com/gadom92/gtelwifi-mainline.git ~/gtelwifi-mainline
```

Uruchom budowanie (dla pełnego wsparcia kamer podaj ścieżkę do oryginalnego firmware Android 4.4, np. `T561XXU0APL1*.zip` lub `AP_*.tar.md5` — skrypt sam wyciągnie tabele rejestrów kamer bez montowania obrazu, przez `debugfs`):

```bash
# Pełny build SM-T561 (gtel3g) z tabelami kamer ze stockowego firmware:
~/gtelwifi-mainline/debian/build-debian.sh /mnt/c/Users/<TwojaNazwa>/Downloads/T561XXU0APL1_fac.zip

# Lub bez stockowego firmware (wszystko poza kamerami działa bez niego):
# ~/gtelwifi-mainline/debian/build-debian.sh

# Szybka aktualizacja samego kernela (boot.img + modules.tar.gz, ~1-2 min):
# ~/gtelwifi-mainline/debian/build-debian.sh --kernel-only
```

Opcjonalne zmienne środowiskowe przed komendą:
- `DTB=sc7730-samsung-gtelwifi.dtb` — jeśli budujesz dla wersji Wi-Fi (**SM-T560**; domyślnie SM-T561 `sc7730-samsung-gtel3g.dtb`),
- `CPU_MAX_KHZ=1300000` — fabryczne taktowanie 1,3 GHz zamiast domyślnego OC `1612000`,
- `TAB_USER=tab` / `TAB_PASS=1234` / `TAB_LOCALE=pl_PL.UTF-8`.

Gotowe pliki pojawią się w `~/gtel3g-debian-out/`:
- `debian-gtel3g-boot.img` (~5,5 MB) — jądro 7.3.1 + DTB dla wszystkich rewizji płyty,
- `debian-gtel3g-rootfs.tar.gz` (~750–850 MB) — kompletny system Debian 13 + Phosh (lub `debian-gtel3g-modules.tar.gz` w trybie `--kernel-only`).

Skopiuj je do Windowsa (np. do Pobranych):
```bash
cp ~/gtel3g-debian-out/debian-gtel3g-* /mnt/c/Users/<TwojaNazwa>/Downloads/
```

---

## 2. Bezpieczna instalacja na eMMC przez TWRP

> **Ważne:** nigdy nie wgrywaj nic na partycje bootloadera, `PARAM`, `PIT`, `EFS` ani `RECOVERY`!
> Zrób najpierw pełną kopię zapasową (szczególnie `EFS`) w TWRP. Wgrywamy wyłącznie **`KERNEL`** (Boot) i **`userdata`** (`/data`).
> *Powrót do Androida/LineageOS to w każdej chwili tylko przywrócenie kopii `Boot` i sformatowanie `Data` w TWRP.*

1. Uruchom tablet w **TWRP** (`Power + Vol Up + Home`) i podłącz kabel USB do komputera.
2. W TWRP wejdź w **Mount** i **odznacz `Data`** (żeby TWRP zwolnił `/data` i `/sdcard`).
3. W **PowerShell** na Windowsie (w katalogu z `adb.exe`) wykonaj kolejno:

```powershell
# 1) Sformatuj userdata na czysty ext4 i zamontuj
./adb shell "umount /sdcard /data/media /data 2>/dev/null; mke2fs -t ext4 -F /dev/block/by-name/userdata && mkdir -p /mnt/linux && mount /dev/block/by-name/userdata /mnt/linux"

# (Opcjonalnie, +1,5 GB na /home) Sformatuj starą partycję Android SYSTEM z etykietą debian-home:
# Debian sam zamontuje ją jako /home i zainicjalizuje katalog użytkownika (przetrwa nawet reinstalację /!).
# Jeśli pominiesz ten krok, /home zostanie na partycji userdata.
./adb shell "umount /system 2>/dev/null; mke2fs -t ext4 -L debian-home -F /dev/block/by-name/SYSTEM"

# 2) Prześlij rootfs bezpośrednio na partycję (nie zapycha RAM-u w /tmp)
./adb push C:\Users\<TwojaNazwa>\Downloads\debian-gtel3g-rootfs.tar.gz /mnt/linux/rootfs.tar.gz

# 3) Rozpakuj system, usuń archiwum i odmontuj
./adb shell "tar -xzpf /mnt/linux/rootfs.tar.gz -C /mnt/linux && rm /mnt/linux/rootfs.tar.gz && sync && umount /mnt/linux"

# 4) Wgraj jądro na partycję KERNEL (Boot) i zrestartuj
./adb push C:\Users\<TwojaNazwa>\Downloads\debian-gtel3g-boot.img /tmp/boot.img
./adb shell "dd if=/tmp/boot.img of=/dev/block/by-name/KERNEL bs=4096 && sync"
./adb reboot
```

*(Plik `debian-gtel3g-boot.img` można też wgrać ręcznie w TWRP: **Install → Install Image → Boot**.)*

---

## 3. Pierwsze uruchomienie i aktywacja kamer

- **Konto domyślne:** użytkownik `tab`, PIN / hasło `1234` (zmień po zalogowaniu przez `passwd`).
- Połącz się z **Wi-Fi** w ustawieniach (lub wejdź przez SSH: `ssh tab@<IP_TABLETU>`, hasło `1234`).
- Aby obie kamery pojawiły się w `libcamera`, PipeWire i aplikacji **Aparat (GLES2)**, uruchom raz na tablecie (jako zwykły użytkownik `tab`, nie `root`; zajmuje ~3–5 min):

```bash
gtel3g-fix-camera
```

Skrypt skompiluje lekką łatkę `sc7730-dcam` dla `libcamera 0.4` oraz łatkę `module-client-node` dla `pipewire 1.4` i zrestartuje PipeWire. Po wszystkim możesz odzyskać ~150 MB miejsca na eMMC:

```bash
sudo apt-get autoremove --purge -y build-essential dpkg-dev meson ninja-build pkg-config patchelf patch \
  libyaml-dev libudev-dev libgnutls28-dev libdbus-1-dev libglib2.0-dev
sudo apt-get clean
```

---

## 4. Przydatne wskazówki na co dzień

- **Klawiatura ekranowa w aplikacjach X11 (np. Minetest):** przytrzymaj palcem przez ~0,5 s **środkowy przycisk Home** albo **cienki biały pasek na dole ekranu** (*home bar*), aby wysunąć/schować `squeekboard`.
- **Instalacja aplikacji i gier:** otwórz **Aplikacje Tab E** z menu Phosh (zakładka **⭐ Polecane** zawiera najlżejsze aplikacje GTK 3 / Wayland / GLES 2.0 oraz 1-klik **KOReader**) albo użyj `sudo apt install <pakiet>` w terminalu.
- **Płynny YouTube:** w **Firefox ESR** warto doinstalować rozszerzenie **uBlock Origin** (przyspiesza strony i oszczędza ~200 MB RAM). Do samego wideo najlżejszy jest `mpv '<link_youtube>'` (domyślnie 720p H.264).
- **Awaryjny dostęp SSH po USB:** bez Wi-Fi tablet wystawia kartę sieciową USB NCM pod adresem **`10.55.0.1`** (`ssh tab@10.55.0.1`, ustaw na PC statyczne IP `10.55.0.2/24`).
- **Zmiana limitu CPU:** edytuj `/etc/samsung-gtelwifi/cpufreq.conf` (`CPU_MAX_KHZ=1300000` lub `1612000`) i wykonaj `sudo systemctl restart samsung-gtelwifi-cpufreq-limit`.
- **Wejście do TWRP / twardy restart:** `sudo reboot recovery` lub `Power + Vol Up + Home`; w razie zawieszenia przytrzymaj `Power + Vol Down` przez ~10 s.

---

## 5. Struktura repozytorium

| Katalog / plik | Przeznaczenie |
|---|---|
| [`patches/`](patches/) | Patche jądra Linux 7.3.1 (`0001`–`0132`, w tym SM-T561 3G i USB OTG Host/Device) |
| [`debian/build-debian.sh`](debian/build-debian.sh) | Kompletny builder jądra 7.3.1 (`boot.img`) i obrazu Debian 13 + Phosh (`rootfs.tar.gz`) w WSL2/Linux (`--kernel-only` dla szybkiej aktualizacji kernela) |
| [`debian/gtelwifi-base.config`](debian/gtelwifi-base.config) | Bazowa konfiguracja kernela SC7730 / Galaxy Tab E |
| [`debian/gtel3g-debian.config`](debian/gtel3g-debian.config) | Rozszerzenie konfiguracji pod Debiana (systemd, ZRAM LZ4/ZSTD, MGLRU, `mq-deadline`, `ext4`, `uinput`, USB OTG Dual-Role + HID/Storage/Serial/Net/Audio) |
| [`debian/fix-camera-debian.sh`](debian/fix-camera-debian.sh) | On-device patcher `libcamera` (`sc7730-dcam`) + `pipewire` (`module-client-node`) |
| [`debian/gtel3g-camera`](debian/gtel3g-camera) | Lekka aplikacja **Aparat (GLES2)** na GPU Mali-400 z autoobrotem, przełączaniem przód/tył i zapisem JPEG |
| [`debian/gtel3g-apps`](debian/gtel3g-apps) | Dotykowy sklep **Aplikacje Tab E** (~120 aplikacji, zakładka ⭐ Polecane, 1-klik KOReader, czyszczenie eMMC) |
| [`debian/gtel3g-navkeys`](debian/gtel3g-navkeys) | Obsługa fizycznych przycisków Home / Ostatnie / Wstecz pod Phosh (`wtype`) |
| [`debian/install-*.sh`](debian/) | Jednokomendowe instalatory powyższych narzędzi na już działającym tablecie |
| [`device/`](device/) | Pliki integracji sprzętowej (ALSA UCM2, Mesa `drirc.conf`, reguły `udev`, `efs-mac`, `cpufreq-limit`, `undim`) |
| [`firmware/brcm/`](firmware/brcm/) | Firmware i NVRAM Wi-Fi / Bluetooth (`BCM43430A1`) |
| [`tools/`](tools/) | `mkbootimg_sprd.py` (pakowanie `boot.img` z SPRD DT) oraz `camtables.py` (ekstrakcja tabel kamer ze stockowego firmware) |

---

## Licencja i podziękowania

- Projekt bazowy i patche mainline `0001`–`0127`: [denizkoekden/gtelwifi-mainline](https://github.com/denizkoekden/gtelwifi-mainline) (GPL-2.0-only, patrz [`LICENSE`](LICENSE)).
- Dodatkowe patche `0128`–`0132` (w tym USB OTG Host/Device), integracja SM-T561 i środowisko Debian 13 + Phosh: gałąź `gtel3g-optimize`.
