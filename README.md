# Batarya Sıcaklığı

macOS menü çubuğunda MacBook bataryasının anlık sıcaklığını gösteren küçük bir uygulama. Tıklayınca son 24 saatin ve son
3 haftanın özeti, bataryanın kendi tuttuğu ömür boyu kayıtları, kapasite ve şarj döngüsü görünür.

- **Hafif:** Swift, yalnız AppKit ve IOKit; dışarıdan hiçbir paket yok. Paket 104 KB. Apple M3'te ölçüldü: bellek ayak izi
  ~13,5 MB, boşta işlemci %0. 15 dakikada bir ölçer (zamanlayıcı toleransı 60 sn: sistem uyandırmaları birleştirebilir),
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

Menü öğesinin ekran okuyucu etiketi "Batarya sıcaklığı 32,6 derece"dir. Menü klavyeyle açılır (Ctrl+F8 ile menü
çubuğuna geçiş). Rakamlar sabit genişlikte yazılır, değer değişince menü çubuğu kaymaz.

## Lisans

MIT — `LICENSE`.
