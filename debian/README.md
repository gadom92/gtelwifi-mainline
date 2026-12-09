# Debian 13 (trixie, armhf) + Phosh dla SM-T561 (`gtel3g`) z wewnętrznego eMMC

Zoptymalizowany, lekki Linux (mainline **7.3.1** + patche `0001`–`0131` + Mesa `lima` + PipeWire + Phosh + ZRAM LZ4 + `mq-deadline` + MGLRU) uruchamiany bezpośrednio z wewnętrznej partycji **`userdata`** na eMMC.

* **Wymagane miejsce w WSL2:** ~5–6 GB (zamiast 350 GB dla Androida)
* **Czas budowania w WSL2:** ~10–15 minut
* **RAM po starcie na tablecie:** ~300–400 MB (z 1,5 GB)

---

## 1. Budowanie w Windows 11 + WSL2 (Ubuntu 24.04)

```bash
sudo apt-get update
sudo apt-get install -y \
  android-sdk-libsparse-utils bc bison build-essential cpio curl \
  debootstrap flex gcc-arm-linux-gnueabihf git kmod libelf-dev \
  libssl-dev python3 qemu-user-static rsync unzip xz-utils

git clone -b gtel3g-optimize https://github.com/gadom92/gtelwifi-mainline.git ~/gtelwifi-mainline

# Z kamerami (podaj pobrany plik T561XXU0APL1*.zip lub *.tar.md5):
~/gtelwifi-mainline/debian/build-debian.sh /mnt/c/Users/<Ty>/Downloads/T561XXU0APL1*.zip

# Lub bez kamer (reszta sprzętu działa w 100% bez stocka):
# ~/gtelwifi-mainline/debian/build-debian.sh
```

*(Opcjonalnie dla OC CPU do 1612 MHz zamiast 1300 MHz: dodaj `CPU_MAX_KHZ=1612000` przed komendą.)*

Wynik znajdziesz w `~/gtel3g-debian-out/`:
* `debian-gtel3g-boot.img` — jądro 7.3.1 + DTB dla wszystkich rewizji SM-T561 (0–11)
* `debian-gtel3g-rootfs.tar.gz` — gotowy system Debian 13 `armhf` + Phosh (polski język, Mesa `lima`, PipeWire + Bluetooth A2DP, kamery z AF, Firefox + `mpv` dostrojone pod H.264 720p, ZRAM LZ4, `mq-deadline`)

---

## 2. Bezpieczna instalacja na eMMC przez TWRP

Nie dotykasz bootloadera, EFS ani TWRP — wgrywasz **wyłącznie** `KERNEL` (Boot) oraz `userdata` (`/data`).

1. Uruchom tablet w **TWRP** (Power + Vol Up + Home) i podłącz kabel USB do PC.
2. W Windows/WSL2 skopiuj pliki na kartę microSD albo bezpośrednio przez `adb`:
   ```bash
   # W TWRP sformatuj userdata na czysty ext4 i zamontuj
   adb shell "umount /data 2>/dev/null || true; mke2fs -t ext4 -F /dev/block/by-name/userdata && mkdir -p /mnt/linux && mount /dev/block/by-name/userdata /mnt/linux"

   # Wypakuj rootfs bezposrednio na partycje userdata (w locie przez adb, nie trzeba kopiowac archiwum!)
   adb shell "tar -xzpf - -C /mnt/linux" < ~/gtel3g-debian-out/debian-gtel3g-rootfs.tar.gz

   # Odmontuj i zsynchronizuj
   adb shell "sync && umount /mnt/linux"

   # Wgraj boot.img na partycje KERNEL (Boot)
   adb push ~/gtel3g-debian-out/debian-gtel3g-boot.img /tmp/boot.img
   adb shell "dd if=/tmp/boot.img of=/dev/block/by-name/KERNEL bs=4096 && sync"
   adb reboot
   ```
   *(Alternatywnie `debian-gtel3g-boot.img` możesz wgrać klikając w TWRP: **Install → Install Image → Boot**.)*

---

## 3. Pierwsze uruchomienie i przydatne wskazówki

* **Domyślne konto:** użytkownik `tab`, hasło `1234` (zmień po zalogowaniu przez `passwd`).
* **Dostęp awaryjny SSH po USB:** po podłączeniu kabla USB tablet wystawia kartę sieciową USB NCM pod adresem **`10.55.0.1`** (`ssh tab@10.55.0.1`).
* **Płynny YouTube na SM-T561:** zamiast ciężkiej strony w przeglądarce używaj `mpv` + `yt-dlp` w 720p H.264:
  ```bash
  mpv --ytdl-format='bestvideo[height<=720][vcodec^=avc1]+bestaudio/best[height<=720]' '<link_youtube>'
  ```
* **Włączenie OC 1612 MHz po instalacji:** edytuj `/etc/samsung-gtelwifi/cpufreq.conf` (`CPU_MAX_KHZ=1612000`) i zrestartuj `sudo systemctl restart samsung-gtelwifi-cpufreq-limit`.
* **Powrót do TWRP w każdej chwili:** przytrzymaj Power + Vol Up + Home (a w razie zawieszenia: Power + Vol Down przez 10 s).
