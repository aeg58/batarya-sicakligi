// Batarya Sıcaklığı — macOS menü çubuğunda batarya sıcaklığı.
// Bağımlılık yok: yalnız AppKit ve IOKit. Veri: IOKit `AppleSmartBattery` › `BatteryData` (yönetici izni gerekmez).
// Birim: `Temperature` 0,01 °C (Apple M3'te ölçüldü: 3259 → 32,6 °C; 0,1 K yorumu bataryanın kendi
// kaydettiği en yüksek değeri aşar). Ölçüm 15 dakikada bir; kayıt ~/.batarya/olcumler.csv.

import AppKit
import IOKit

let olcumAraligi: TimeInterval = 15 * 60
let kayitKlasoru = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".batarya")
let kayitDosyasi = kayitKlasoru.appendingPathComponent("olcumler.csv")

struct Okuma {
    var sicaklik: Double          // °C
    var omurOrtalama: Double?     // °C
    var omurEnDusuk: Int?
    var omurEnYuksek: Int?
    var omurOlcum: Int?
    var kapasite: Int?            // mAh, şimdiki en yüksek
    var tasarim: Int?             // mAh, ilk
    var dongu: Int?
    var sarjOluyor: Bool
    var adaptor: Bool
}

func bataryaOku() -> Okuma? {
    let servis = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    guard servis != 0 else { return nil }
    defer { IOObjectRelease(servis) }
    var ozellikler: Unmanaged<CFMutableDictionary>?
    guard IORegistryEntryCreateCFProperties(servis, &ozellikler, kCFAllocatorDefault, 0) == KERN_SUCCESS,
          let kok = ozellikler?.takeRetainedValue() as? [String: Any] else { return nil }
    var veri = kok["BatteryData"] as? [String: Any] ?? [:]
    if veri["Temperature"] == nil {  // Apple silikonda BatteryData alt kayıtta (ölçüldü: IORegistryEntryChildren)
        var yineleyici: io_iterator_t = 0
        if IORegistryEntryGetChildIterator(servis, kIOServicePlane, &yineleyici) == KERN_SUCCESS {
            var cocuk = IOIteratorNext(yineleyici)
            while cocuk != 0 {
                var cp: Unmanaged<CFMutableDictionary>?
                if IORegistryEntryCreateCFProperties(cocuk, &cp, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                   let d = cp?.takeRetainedValue() as? [String: Any], let bd = d["BatteryData"] as? [String: Any],
                   bd["Temperature"] != nil {
                    veri = bd
                }
                IOObjectRelease(cocuk)
                cocuk = IOIteratorNext(yineleyici)
            }
            IOObjectRelease(yineleyici)
        }
    }
    let omur = veri["LifetimeData"] as? [String: Any] ?? [:]
    let hamSicaklik = (veri["Temperature"] as? Int) ?? (kok["Temperature"] as? Int)
    guard let ham = hamSicaklik else { return nil }
    return Okuma(
        sicaklik: Double(ham) / 100.0,
        omurOrtalama: (omur["AverageTemperature"] as? Int).map { Double($0) / 10.0 },
        omurEnDusuk: omur["MinimumTemperature"] as? Int,
        omurEnYuksek: omur["MaximumTemperature"] as? Int,
        omurOlcum: omur["TemperatureSamples"] as? Int,
        kapasite: (veri["AppleRawMaxCapacity"] as? Int) ?? (kok["AppleRawMaxCapacity"] as? Int),
        tasarim: (veri["DesignCapacity"] as? Int) ?? (kok["DesignCapacity"] as? Int),
        dongu: (kok["CycleCount"] as? Int) ?? (veri["CycleCount"] as? Int),
        sarjOluyor: (kok["IsCharging"] as? Bool) ?? false,
        adaptor: (kok["ExternalConnected"] as? Bool) ?? false
    )
}

// ---- kayıt ----------------------------------------------------------------------------
func kaydet(_ o: Okuma) {
    try? FileManager.default.createDirectory(at: kayitKlasoru, withIntermediateDirectories: true)
    let satir = "\(Int(Date().timeIntervalSince1970)),\(String(format: "%.2f", o.sicaklik))\n"
    if let h = try? FileHandle(forWritingTo: kayitDosyasi) {
        h.seekToEndOfFile(); h.write(satir.data(using: .utf8)!); try? h.close()
    } else {
        try? ("zaman,sicaklik\n" + satir).write(to: kayitDosyasi, atomically: true, encoding: .utf8)
    }
}

/// Son `saniye` içindeki ölçümlerin ortalaması ve en yükseği (yoksa nil).
func ozet(son saniye: TimeInterval) -> (ort: Double, enYuksek: Double, n: Int)? {
    guard let metin = try? String(contentsOf: kayitDosyasi, encoding: .utf8) else { return nil }
    let esik = Date().timeIntervalSince1970 - saniye
    var toplam = 0.0, enYuksek = -Double.infinity, n = 0
    for satir in metin.split(separator: "\n").dropFirst() {
        let p = satir.split(separator: ",")
        guard p.count == 2, let z = Double(p[0]), let s = Double(p[1]), z >= esik else { continue }
        toplam += s; enYuksek = max(enYuksek, s); n += 1
    }
    return n > 0 ? (toplam / Double(n), enYuksek, n) : nil
}

func derece(_ d: Double) -> String { String(format: "%.1f", d).replacingOccurrences(of: ".", with: ",") }
func sayi(_ n: Int) -> String {
    let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "tr_TR")
    return f.string(from: NSNumber(value: n)) ?? "\(n)"
}

// ---- komut satırı: `--olc` tek okuma (sınav için), menü çubuğu açılmaz -------------------------
if CommandLine.arguments.contains("--olc") {
    guard let o = bataryaOku() else { print("{\"hata\":\"okunamadi\"}"); exit(1) }
    print("{\"sicaklik\":\(o.sicaklik),\"omur_en_yuksek\":\(o.omurEnYuksek ?? -1),\"kapasite\":\(o.kapasite ?? -1),\"dongu\":\(o.dongu ?? -1)}")
    exit(0)
}

// ---- menü çubuğu --------------------------------------------------------------------------
final class Uygulama: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var oge: NSStatusItem!
    var zamanlayici: Timer?
    var son: Okuma?

    func applicationDidFinishLaunching(_ n: Notification) {
        oge = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        oge.menu = menu
        olc()
        zamanlayici = Timer.scheduledTimer(withTimeInterval: olcumAraligi, repeats: true) { [weak self] _ in self?.olc() }
        zamanlayici?.tolerance = 60  // sistem uyandırmaları birleştirebilsin (enerji)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(uyandi),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc func uyandi() { olc() }

    func olc() {
        guard let o = bataryaOku() else { oge.button?.title = "–°"; return }
        son = o
        kaydet(o)
        let yazi = "\(derece(o.sicaklik))°"
        // Renk yalnız ek ipucu: bataryanın kendi kaydettiği en yüksek değere 3 °C'den yakınsa turuncu.
        let yakin = o.omurEnYuksek.map { o.sicaklik >= Double($0) - 3 } ?? false
        let ozn: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
            .foregroundColor: yakin ? NSColor.systemOrange : NSColor.labelColor,
        ]
        oge.button?.attributedTitle = NSAttributedString(string: yazi, attributes: ozn)
        oge.button?.setAccessibilityLabel("Batarya sıcaklığı \(derece(o.sicaklik)) derece"
                                          + (yakin ? ", bataryanın şimdiye kadarki en yükseğine yakın" : ""))
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        olc()
        menu.removeAllItems()
        func satir(_ s: String) { let m = NSMenuItem(title: s, action: nil, keyEquivalent: ""); m.isEnabled = false; menu.addItem(m) }
        guard let o = son else { satir("Batarya okunamadı"); return }
        satir("Batarya sıcaklığı: \(derece(o.sicaklik)) °C")
        satir(o.sarjOluyor ? "Şarj oluyor" : (o.adaptor ? "Şarj olmuyor · adaptör takılı" : "Bataryadan çalışıyor"))
        menu.addItem(.separator())
        if let g = ozet(son: 24 * 3600) { satir("Son 24 saat: ort. \(derece(g.ort)) · en yüksek \(derece(g.enYuksek)) °C") }
        if let h = ozet(son: 21 * 24 * 3600) { satir("Son 3 hafta: ort. \(derece(h.ort)) · en yüksek \(derece(h.enYuksek)) °C (\(sayi(h.n)) ölçüm)") }
        if let a = o.omurOrtalama { satir("Ömür boyu ortalama: \(derece(a)) °C") }
        if let d = o.omurEnDusuk, let y = o.omurEnYuksek { satir("Ömür boyu en düşük / en yüksek: \(d) / \(y) °C") }
        if let n = o.omurOlcum { satir("Bataryanın ölçüm sayısı: \(sayi(n))") }
        if let k = o.kapasite, let t = o.tasarim, t > 0 {
            satir("Kapasite: \(sayi(k)) / \(sayi(t)) mAh · %\(derece(Double(k) / Double(t) * 100))")
        }
        if let c = o.dongu { satir("Şarj döngüsü: \(c)") }
        menu.addItem(.separator())
        satir("Apple'ın ortam önerisi: 10–35 °C, ideal 16–22 °C")
        menu.addItem(.separator())
        let cik = NSMenuItem(title: "Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(cik)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // Dock'ta görünmez
let temsilci = Uygulama()
app.delegate = temsilci
app.run()
