# Batarya Sıcaklığı

macOS menü çubuğunda MacBook bataryasının anlık sıcaklığını gösteren küçük bir uygulama. Tıklayınca açılan pencerede
büyük sıcaklık, bataryanın kendi kaydettiği ömür boyu aralık (en düşük → en yüksek, ortalama), son 24 saatin en yükseği
ve kapasite görünür.

<img src="docs/pencere-acik.png" width="272" alt="Açık temada pencere"> <img src="docs/pencere-koyu.png" width="272" alt="Koyu temada pencere">

- **Hafif:** Swift, yalnız Apple'ın kendi çerçeveleri (AppKit, SwiftUI, IOKit); dışarıdan hiçbir paket yok. Paket 140 KB.
  Apple M3'te ölçüldü: bellek ayak izi ~14 MB, boşta işlemci %0. 15 dakikada bir ölçer (zamanlayıcı toleransı 60 sn: sistem uyandırmaları birleştirebilir),
  Mac uykudan uyanınca bir kez daha.
- **İzin istemez:** veri IOKit `AppleSmartBattery › BatteryData`'dan okunur, yönetici izni gerekmez.
- **Veri Mac'te kalır:** ölçümler `~/.batarya/olcumler.csv` dosyasına yazılır, hiçbir yere gönderilmez.

## Kurulum

Gereken: Xcode Command Line Tools (`xcode-select --install`), macOS 13 ya da sonrası.

```sh
./build.sh                                   # build/BataryaSicakligi.app
ditto build/BataryaSicakligi.app ~/Applications/BataryaSicakligi.app
open ~/Applications/BataryaSicakligi.app
```

Mac açılınca kendiliğinden başlaması için:

```sh
cp io.github.aeg58.batarya-sicakligi.plist ~/Library/LaunchAgents/
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/io.github.aeg58.batarya-sicakligi.plist
```

Kaldırmak için: menüden **Çık**, sonra `launchctl bootout gui/$(id -u)/io.github.aeg58.batarya-sicakligi` ve iki dosyayı
(`~/Applications/BataryaSicakligi.app`, `~/Library/LaunchAgents/io.github.aeg58.batarya-sicakligi.plist`) silin.

## Sıcaklığın birimi

Apple `Temperature` alanının birimini belgelemiyor; internetteki kaynaklar 0,01 °C ile 0,1 K arasında çelişiyor. Apple M3'te
ölçüldü: ham değer 3259, bataryanın kendi kaydettiği en yüksek sıcaklık (`LifetimeData › MaximumTemperature`) 42 °C.
0,01 °C ile 32,6 °C eder; 0,1 K ile 52,8 °C eder ve bataryanın hiç görmediği bir değer olur. Uygulama 0,01 °C kullanır.
Uygulamanın gösterdiği değer, aynı andaki `ioreg -rn AppleSmartBattery -l` okumasıyla karşılaştırıldı (aynı).

Tek okuma, menü çubuğu açmadan: `build/BataryaSicakligi.app/Contents/MacOS/BataryaSicakligi --olc`

## "35 °C üstü batarya için zararlı" mı?

Apple'ın [batarya sayfası](https://www.apple.com/batteries/maximizing-performance/) 35 °C'yi **ortam** sıcaklığı için
veriyor (ideal 16–22 °C); batarya hücresinin kendisi için bir sayı yayımlamıyor. Bu yüzden uygulama sabit bir "riskli"
eşiği göstermez. Değer yalnız bataryanın şimdiye kadar kaydettiği en yüksek sıcaklığa 3 °C'den fazla yaklaşınca turuncu
olur; sayı her zaman yazılıdır (renk tek başına anlam taşımaz).

## Erişilebilirlik

Menü öğesinin ve penceredeki büyük değerin ekran okuyucu etiketi "Batarya sıcaklığı 32,6 derece"dir; renkli şerit ekran
okuyucuya aralık olarak okunur. Rakamlar sabit genişlikte yazılır, değer değişince menü çubuğu kaymaz.

## Menü çubuğu kalabalıksa

Çentikli MacBook'larda menü çubuğuna sığmayan simgeler çentiğin altında kalır. Öğeyi **⌘ tuşuna basılı tutup sürükleyerek**
saate yakın bir yere taşıyın; yeri hatırlanır.

## Lisans

MIT — `LICENSE`.
