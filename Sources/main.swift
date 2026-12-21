// Batarya Sıcaklığı — macOS menü çubuğunda batarya sıcaklığı.
// Bağımlılık yok: yalnız AppKit ve IOKit. Veri: IOKit `AppleSmartBattery` › `BatteryData` (yönetici izni gerekmez).
// Birim: `Temperature` 0,01 °C (Apple M3'te ölçüldü: 3259 → 32,6 °C; 0,1 K yorumu bataryanın kendi
// kaydettiği en yüksek değeri aşar). Ölçüm 15 dakikada bir; kayıt ~/.batarya/olcumler.csv.

import AppKit
import IOKit
import SwiftUI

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

// ---- açılır pencere (SwiftUI) ------------------------------------------------------------
struct Pencere: View {
    let o: Okuma
    let gun: (ort: Double, enYuksek: Double, n: Int)?
    let cik: () -> Void

    private var dusuk: Double { Double(o.omurEnDusuk ?? 10) }
    private var yuksek: Double { Double(max(o.omurEnYuksek ?? 45, Int(o.sicaklik.rounded(.up)))) }
    private func oran(_ d: Double) -> Double { yuksek > dusuk ? min(max((d - dusuk) / (yuksek - dusuk), 0), 1) : 0.5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Batarya").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Button(action: cik) { Image(systemName: "power").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(.plain).foregroundStyle(.tertiary).help("Çık")
                    .accessibilityLabel("Uygulamadan çık")
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(derece(o.sicaklik)).font(.system(size: 46, weight: .semibold, design: .rounded)).monospacedDigit()
                Text("°C").font(.system(size: 20, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Batarya sıcaklığı \(derece(o.sicaklik)) derece")

            // Şerit: bataryanın ömür boyu en düşük → en yüksek aralığı; işaret = şimdi, ince çizgi = ömür ortalaması
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [Color(red: 0.36, green: 0.66, blue: 0.90),
                                                           Color(red: 0.56, green: 0.86, blue: 0.72),
                                                           Color(red: 0.95, green: 0.79, blue: 0.41),
                                                           Color(red: 1.00, green: 0.44, blue: 0.35)],
                                                  startPoint: .leading, endPoint: .trailing))
                        .frame(height: 8)
                    if let a = o.omurOrtalama {
                        Rectangle().fill(.white.opacity(0.9)).frame(width: 2, height: 8)
                            .offset(x: g.size.width * oran(a) - 1)
                    }
                    Circle().fill(.primary).frame(width: 14, height: 14)
                        .overlay(Circle().stroke(.background, lineWidth: 2))
                        .offset(x: g.size.width * oran(o.sicaklik) - 7)
                }
            }
            .frame(height: 14)
            .accessibilityHidden(true)
            HStack {
                Text("\(Int(dusuk))°"); Spacer()
                if let a = o.omurOrtalama { Text("ort. \(derece(a))°") }
                Spacer(); Text("\(Int(yuksek))°")
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit().padding(.top, -8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Bataryanın ömür boyu aralığı \(Int(dusuk)) ile \(Int(yuksek)) derece")

            HStack(alignment: .top, spacing: 10) {
                Kutu(baslik: "24 saat en çok", deger: gun.map { "\(derece($0.enYuksek))°" } ?? "ölçülüyor")
                Kutu(baslik: "Kapasite", deger: (o.kapasite != nil && (o.tasarim ?? 0) > 0)
                     ? "%\(Int((Double(o.kapasite!) / Double(o.tasarim!) * 100).rounded()))" : "–")
            }
        }
        .padding(18)
        .frame(width: 272)
    }
}

struct Kutu: View {
    let baslik: String
    let deger: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(baslik).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(deger).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(1)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9).fill(.quaternary.opacity(0.5)))
        .accessibilityElement(children: .combine)
    }
}

// ---- menü çubuğu --------------------------------------------------------------------------
final class Uygulama: NSObject, NSApplicationDelegate {
    var oge: NSStatusItem!
    var zamanlayici: Timer?
    var son: Okuma?
    let acilir = NSPopover()

    func applicationDidFinishLaunching(_ n: Notification) {
        oge = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        oge.autosaveName = "BataryaSicakligi"  // ⌘ ile sürüklenen yer hatırlansın
        oge.button?.target = self
        oge.button?.action = #selector(tiklandi)
        acilir.behavior = .transient  // dışarı tıklayınca kapanır
        acilir.animates = true
        olc()
        zamanlayici = Timer.scheduledTimer(withTimeInterval: olcumAraligi, repeats: true) { [weak self] _ in self?.olc() }
        zamanlayici?.tolerance = 60  // sistem uyandırmaları birleştirebilsin (enerji)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(uyandi),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc func uyandi() { olc() }

    @objc func tiklandi() {
        if acilir.isShown { acilir.performClose(nil); return }
        olc()
        guard let o = son, let b = oge.button else { return }
        acilir.contentViewController = NSHostingController(rootView: Pencere(o: o, gun: ozet(son: 24 * 3600)) {
            NSApp.terminate(nil)
        })
        acilir.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        acilir.contentViewController?.view.window?.makeKey()
    }

    @objc func kapat() { acilir.performClose(nil) }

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
}

// `--resim <klasör>`: pencereyi açık ve koyu temada PNG olarak çizer (görsel denetim için; menü çubuğu açılmaz)
if let i = CommandLine.arguments.firstIndex(of: "--resim"), i + 1 < CommandLine.arguments.count, let o = bataryaOku() {
    let klasor = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    MainActor.assumeIsolated {
    for (ad, gorunum) in [("acik", NSAppearance.Name.aqua), ("koyu", NSAppearance.Name.darkAqua)] {
        NSAppearance(named: gorunum)!.performAsCurrentDrawingAppearance {
            let r = ImageRenderer(content: Pencere(o: o, gun: ozet(son: 24 * 3600)) {}
                .background(ad == "koyu" ? Color(white: 0.17) : Color(white: 0.97))
                .environment(\.colorScheme, ad == "koyu" ? .dark : .light))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: klasor.appendingPathComponent("pencere-\(ad).png"))
            }
        }
    }
    }
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // Dock'ta görünmez
let temsilci = Uygulama()
app.delegate = temsilci
app.run()
