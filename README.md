# Reverse USB tethering on Realme Moon (RMX2193)

Give Moon internet from a Linux PC over its USB data cable. Android apps see a normal Ethernet connection. USB debugging still works, and Android’s VPN slot stays free. The tested setup used Android 12 (API 31), Magisk 31.1, a Moonlight 4.14.186 kernel with RNDIS support, and NetworkManager on the PC.

**[Download the tested Magisk module](https://github.com/shauryadotp/android-rmx2193-moon-reverse-rndis/raw/refs/heads/main/Moon-Reverse-USB-Magisk.zip)**

SHA-256: `5b7903af1eb9f52141bec6c75073506cfc2236f303b9c39c4ad6d0be898acf6e`

## Set it up

1. **Enable RNDIS on Moon.** With USB debugging enabled, run `adb devices -l` and select Moon’s serial (especially if another phone supplies the PC’s internet):

   ```sh
   export MOON=your_moon_adb_serial
   adb -s "$MOON" shell svc usb setScreenUnlockedFunctions rndis
   adb -s "$MOON" wait-for-device
   adb -s "$MOON" shell svc usb setFunctions rndis
   ```

   ADB can disconnect briefly as USB changes modes. The first command on the phone saves the unlocked-screen USB default; the second selects RNDIS now. The tested phone also had a separate always-RNDIS boot script. The module does not force a USB mode: if Android switches to charging-only, select RNDIS again.

2. **Configure the PC to share internet.** Use `ip -4 route show default` to identify the upstream link, then `nmcli device status` to find **Moon’s USB interface**. On the tested PC, `enp0s20f0u1` was the internet uplink and `enp0s20f0u4` was Moon. Create this profile **once**, on the Moon interface only:

   ```sh
   MOON_IF=enp0s20f0u4   # replace with your Moon-facing interface
   nmcli con add type ethernet ifname "$MOON_IF" con-name moon-reverse \
     connection.autoconnect yes connection.autoconnect-priority 10 \
     ipv4.method shared ipv4.addresses 10.42.50.1/24 \
     ipv4.never-default yes ipv6.method disabled
   ```

   Use `sudo nmcli` if your desktop requires it. Choose an unused subnet if `10.42.50.0/24` overlaps an existing route. NetworkManager provides DHCP, DNS forwarding, and IPv4 NAT. The original PC connection profile can stay in place.

3. **Install the ZIP in Magisk → Modules → Install from storage, then reboot Moon.** Alternatively, from the directory containing the ZIP:

   ```sh
   adb -s "$MOON" push Moon-Reverse-USB-Magisk.zip /data/local/tmp/
   adb -s "$MOON" shell 'su -c "magisk --install-module /data/local/tmp/Moon-Reverse-USB-Magisk.zip"'
   adb -s "$MOON" reboot
   ```

   After reconnecting, `nmcli device status` should show `moon-reverse` on the Moon interface. If another profile won, run `nmcli con up moon-reverse`. The profile is bound to the interface name; use the same USB port or update the profile if the name changes.

## Verify from the phone

```sh
adb -s "$MOON" shell getprop sys.usb.state
adb -s "$MOON" shell 'ip -4 addr show rndis0'
adb -s "$MOON" shell 'dumpsys connectivity | grep -m2 -E "Active default network|Ethernet CONNECTED"'
adb -s "$MOON" shell 'curl -4 -fsS -o /dev/null -w "%{http_code}\n" https://example.com'
```

After reboot on the tested device, USB reported `rndis,adb`; Android selected `rndis0` as its **validated default network**, received `10.42.50.241/24` by DHCP, and used `10.42.50.1` as both gateway and DNS. The HTTPS check returned `200`. The phone’s DHCP address can change. If the ROM has no `curl`, turn off Wi-Fi and mobile data and load a webpage in the browser.

## What the overlays change

On this ROM, `rndis0` is normally a downstream tethering interface: **Moon** runs DHCP for the PC. Meanwhile Android’s Ethernet service only tracks interfaces matching `eth\d`. Two static product overlays reverse those roles:

| Source | Target | Effective value |
|---|---|---|
| [Ethernet](overlays/Ethernet/res/values/config.xml) | `android:string/config_ethernet_iface_regex` | `(eth[0-9]+\|rndis0)` |
| [Tethering](overlays/Tethering/res/values/config.xml) | `com.android.networkstack.tethering:array/config_tether_usb_regexs` (`TetheringConfig`) | `usb[0-9]+` only |

Magisk mounts both APKs under `/product/overlay`. The stock Moon ROM already has product and vendor tethering overlays; the **effective** values matter. If Android still serves DHCP or never requests a lease, check:

```sh
adb -s "$MOON" shell cmd overlay lookup android android:string/config_ethernet_iface_regex
adb -s "$MOON" shell cmd overlay lookup com.android.networkstack.tethering com.android.networkstack.tethering:array/config_tether_usb_regexs
adb -s "$MOON" shell dumpsys ethernet
```

The first two commands should print the values above, and `dumpsys ethernet` should list `rndis0` under **Tracking interfaces**. If Moon has a lease but no internet, check that the PC itself is online and its default route goes through its upstream interface.

## Build in GitHub Codespaces

Only the overlay APKs and Magisk ZIP are built. The kernel is not rebuilt. Use a Linux x86-64 Codespace with a JDK (`java` and `keytool`), `openssl`, `curl`, `zip`, and `unzip`.

From a PC with the phone attached, set `CS` to the Codespace name (`gh codespace list`), then send the framework resources from **the ROM you are targeting**:

```sh
CS=your_codespace_name
adb -s "$MOON" pull /system/framework/framework-res.apk /tmp/moon-framework-res.apk
gh codespace cp -c "$CS" /tmp/moon-framework-res.apk remote:moon-framework-res.apk
```

Inside the Codespace, from the root of this repository:

```sh
mkdir -p inputs toolchain
cp ~/moon-framework-res.apk inputs/framework-res.apk
curl -fL --retry 3 https://dl.google.com/android/repository/build-tools_r34-linux.zip \
  -o toolchain/build-tools.zip
unzip -qo toolchain/build-tools.zip -d toolchain
./build.sh
```

The result is `build/Moon-Reverse-USB-Magisk.zip`. The build generates a private signing key under `keys/` on first use. Keep it for subsequent builds; neither the key nor the phone’s framework APK belongs in git. A fresh build uses your own key and will have a different checksum from the tested ZIP.

## Undo

Disable **Moon USB reverse tethering** in Magisk (or remove it) and reboot Moon. On the PC, run `nmcli con delete moon-reverse`. Reconnect the previous USB profile if needed (`nmcli con up moon-local` on the tested PC). With the overlays disabled, RNDIS returns to ordinary **phone-to-PC** tethering.
