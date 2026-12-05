import RealityKit
import UIKit

/// Откуда берётся 3D-модель.
enum ModelSource {
    /// Файл Models/<name>.usdz в бандле (скачивается при сборке).
    /// fallback — упрощённая модель из кода, если файл не скачался.
    case usdz(String, fallback: (() -> Entity)? = nil)
}

struct CatalogItem: Identifiable {
    let id: String
    let title: String
    let symbol: String          // SF Symbol для карточки каталога
    let targetSize: Float?      // наибольший габарит в метрах; nil = реальный размер модели
    let source: ModelSource

    var usdzURL: URL? {
        guard case .usdz(let name, _) = source else { return nil }
        return Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "Models")
            ?? Bundle.main.url(forResource: name, withExtension: "usdz")
    }

    var fallback: (() -> Entity)? {
        if case .usdz(_, let f) = source { return f }
        return nil
    }

    /// Модель есть в сборке: файл скачался или есть запасная модель из кода.
    var isAvailable: Bool { usdzURL != nil || fallback != nil }
}

enum Catalog {
    static let all: [CatalogItem] = [
        // Фотореалистичная мебель Poly Haven (CC0), реальные размеры
        CatalogItem(id: "sofa", title: "Диван", symbol: "sofa", targetSize: nil,
                    source: .usdz("ph_sofa", fallback: Furniture.sofa)),
        CatalogItem(id: "armchair", title: "Кресло", symbol: "chair.lounge", targetSize: nil,
                    source: .usdz("ph_armchair", fallback: Furniture.chair)),
        CatalogItem(id: "lounge", title: "Лаунж-кресло", symbol: "chair.lounge.fill", targetSize: nil,
                    source: .usdz("ph_lounge_chair")),
        CatalogItem(id: "coffee", title: "Журн. столик", symbol: "table.furniture", targetSize: nil,
                    source: .usdz("ph_coffee_table", fallback: Furniture.table)),
        CatalogItem(id: "dining", title: "Обеденный стол", symbol: "table.furniture.fill", targetSize: nil,
                    source: .usdz("ph_dining_table", fallback: Furniture.table)),
        CatalogItem(id: "chair", title: "Стул", symbol: "chair", targetSize: nil,
                    source: .usdz("ph_dining_chair", fallback: Furniture.chair)),
        CatalogItem(id: "nightstand", title: "Тумба", symbol: "cabinet", targetSize: nil,
                    source: .usdz("ph_nightstand", fallback: Furniture.nightstand)),
        CatalogItem(id: "bookshelf", title: "Стеллаж", symbol: "books.vertical", targetSize: nil,
                    source: .usdz("ph_bookshelf", fallback: Furniture.shelf)),
        CatalogItem(id: "ottoman", title: "Пуф", symbol: "square.fill", targetSize: nil,
                    source: .usdz("ph_ottoman")),
        // Предметы интерьера из Apple AR Quick Look Gallery
        CatalogItem(id: "teapot", title: "Чайник", symbol: "cup.and.saucer", targetSize: 0.22, source: .usdz("teapot")),
        CatalogItem(id: "guitar", title: "Гитара", symbol: "guitars", targetSize: 1.0, source: .usdz("fender_stratocaster")),
        CatalogItem(id: "robot", title: "Робот", symbol: "gearshape.2", targetSize: 0.4, source: .usdz("robot")),
        CatalogItem(id: "car", title: "Машинка", symbol: "car", targetSize: 0.3, source: .usdz("toy_car")),
    ]

    static var available: [CatalogItem] { all.filter { $0.isAvailable } }
}

// MARK: - Запасная мебель из примитивов (если USDZ не скачался)

enum Furniture {
    static let wood = UIColor(red: 0.62, green: 0.44, blue: 0.28, alpha: 1)
    static let darkWood = UIColor(red: 0.36, green: 0.25, blue: 0.17, alpha: 1)
    static let fabric = UIColor(red: 0.33, green: 0.45, blue: 0.58, alpha: 1)
    static let cushion = UIColor(red: 0.42, green: 0.55, blue: 0.68, alpha: 1)
    static let metal = UIColor(white: 0.18, alpha: 1)
    static let white = UIColor(white: 0.93, alpha: 1)

    /// Параллелепипед: size — габариты (м), center — центр относительно пола модели.
    static func box(_ size: SIMD3<Float>, at center: SIMD3<Float>, _ color: UIColor,
                    radius: Float = 0.005, metallic: Bool = false) -> ModelEntity {
        let r = min(radius, size.min() / 2 * 0.95)
        let e = ModelEntity(mesh: .generateBox(size: size, cornerRadius: r),
                            materials: [SimpleMaterial(color: color, roughness: metallic ? 0.3 : 0.8, isMetallic: metallic)])
        e.position = center
        return e
    }

    static func table() -> Entity {
        let root = Entity()
        let w: Float = 1.2, d: Float = 0.7, h: Float = 0.75, top: Float = 0.04, leg: Float = 0.05
        root.addChild(box([w, top, d], at: [0, h - top / 2, 0], wood, radius: 0.01))
        for sx in [-1, 1] as [Float] {
            for sz in [-1, 1] as [Float] {
                let x = sx * (w / 2 - 0.07), z = sz * (d / 2 - 0.07)
                root.addChild(box([leg, h - top, leg], at: [x, (h - top) / 2, z], darkWood))
            }
        }
        return root
    }

    static func chair() -> Entity {
        let root = Entity()
        let s: Float = 0.45, seatH: Float = 0.45, leg: Float = 0.04
        root.addChild(box([s, 0.04, s], at: [0, seatH, 0], wood, radius: 0.01))
        for sx in [-1, 1] as [Float] {
            for sz in [-1, 1] as [Float] {
                root.addChild(box([leg, seatH - 0.02, leg],
                                  at: [sx * (s / 2 - 0.03), (seatH - 0.02) / 2, sz * (s / 2 - 0.03)], darkWood))
            }
        }
        // спинка сзади (-Z), лицевая сторона смотрит на +Z
        root.addChild(box([s, 0.42, 0.04], at: [0, seatH + 0.23, -s / 2 + 0.02], wood, radius: 0.01))
        return root
    }

    static func sofa() -> Entity {
        let root = Entity()
        let w: Float = 1.9, d: Float = 0.88
        root.addChild(box([w, 0.28, d], at: [0, 0.22, 0], fabric, radius: 0.03))                 // основание
        root.addChild(box([w - 0.3, 0.12, d - 0.2], at: [0, 0.42, 0.06], cushion, radius: 0.04)) // сиденье
        root.addChild(box([w, 0.5, 0.2], at: [0, 0.55, -d / 2 + 0.1], fabric, radius: 0.05))     // спинка
        for sx in [-1, 1] as [Float] {
            root.addChild(box([0.15, 0.55, d], at: [sx * (w / 2 - 0.075), 0.355, 0], fabric, radius: 0.05)) // подлокотники
            for sz in [-1, 1] as [Float] {
                root.addChild(box([0.05, 0.08, 0.05], at: [sx * (w / 2 - 0.1), 0.04, sz * (d / 2 - 0.1)], darkWood))
            }
        }
        return root
    }

    static func shelf() -> Entity {
        let root = Entity()
        let w: Float = 0.8, h: Float = 1.8, d: Float = 0.35, t: Float = 0.025
        for sx in [-1, 1] as [Float] {
            root.addChild(box([t, h, d], at: [sx * (w / 2 - t / 2), h / 2, 0], white))
        }
        root.addChild(box([w, h, 0.01], at: [0, h / 2, -d / 2 + 0.005], white))
        let levels: [Float] = [0.02, 0.45, 0.9, 1.35, h - t / 2]
        for y in levels {
            root.addChild(box([w - 2 * t, t, d], at: [0, y, 0], white))
        }
        // книги на полках
        let colors: [UIColor] = [.systemRed, .systemTeal, .systemOrange, .systemIndigo, .systemGreen, .systemBrown]
        for (li, y) in levels.dropLast().enumerated() {
            var x: Float = -w / 2 + t + 0.03
            var i = li
            while x < w / 2 - t - 0.06 {
                let bw: Float = 0.025 + Float(i % 3) * 0.01
                let bh: Float = 0.22 + Float((i * 7) % 5) * 0.025
                root.addChild(box([bw, bh, 0.22], at: [x + bw / 2, y + t / 2 + bh / 2, 0.02], colors[i % colors.count]))
                x += bw + 0.004
                i += 1
                if (i + li) % 9 == 0 { x += 0.12 }   // промежутки между стопками
            }
        }
        return root
    }

    static func floorLamp() -> Entity {
        let root = Entity()
        root.addChild(box([0.3, 0.03, 0.3], at: [0, 0.015, 0], metal, radius: 0.012, metallic: true))
        root.addChild(box([0.03, 1.45, 0.03], at: [0, 0.75, 0], metal, radius: 0.012, metallic: true))
        let glow = UnlitMaterial(color: UIColor(red: 1.0, green: 0.93, blue: 0.75, alpha: 1))
        let shade = ModelEntity(mesh: .generateBox(size: [0.42, 0.32, 0.42], cornerRadius: 0.06), materials: [glow])
        shade.position = [0, 1.55, 0]
        root.addChild(shade)
        return root
    }

    static func nightstand() -> Entity {
        let root = Entity()
        let w: Float = 0.5, h: Float = 0.55, d: Float = 0.4
        root.addChild(box([w, h - 0.06, d], at: [0, 0.06 + (h - 0.06) / 2, 0], white, radius: 0.01))
        for sx in [-1, 1] as [Float] {
            for sz in [-1, 1] as [Float] {
                root.addChild(box([0.03, 0.06, 0.03], at: [sx * (w / 2 - 0.04), 0.03, sz * (d / 2 - 0.04)], darkWood))
            }
        }
        for y: Float in [0.2, 0.42] {
            root.addChild(box([w - 0.06, 0.18, 0.01], at: [0, y, d / 2 + 0.005], wood, radius: 0.004))
            let knob = ModelEntity(mesh: .generateSphere(radius: 0.015),
                                   materials: [SimpleMaterial(color: metal, roughness: 0.3, isMetallic: true)])
            knob.position = [0, y, d / 2 + 0.02]
            root.addChild(knob)
        }
        return root
    }
}
