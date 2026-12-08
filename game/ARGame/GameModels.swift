import RealityKit
import UIKit

// MARK: - Процедурная геометрия (собственные 3D-модели, построенные из вершин)

enum Geo {
    /// Сетка из массивов вершин, нормалей и индексов треугольников.
    static func mesh(positions: [SIMD3<Float>], normals: [SIMD3<Float>], indices: [UInt32]) -> MeshResource {
        var d = MeshDescriptor(name: "procedural")
        d.positions = MeshBuffers.Positions(positions)
        d.normals = MeshBuffers.Normals(normals)
        // добавляем треугольники с обратным обходом — грани видны с обеих сторон
        var both = indices
        for i in stride(from: 0, to: indices.count, by: 3) {
            both += [indices[i], indices[i + 2], indices[i + 1]]
        }
        d.primitives = .triangles(both)
        return (try? MeshResource.generate(from: [d])) ?? .generateBox(size: 0.02)
    }

    /// Выдавливание плоского контура (в плоскости XZ, вокруг начала координат) на высоту h по оси Y.
    static func prism(_ outline: [SIMD2<Float>], height h: Float) -> MeshResource {
        var p: [SIMD3<Float>] = [], n: [SIMD3<Float>] = [], idx: [UInt32] = []
        let top = h / 2, bottom = -h / 2, count = outline.count
        // верхняя и нижняя крышки — веер треугольников из центра
        for (y, ny) in [(top, Float(1)), (bottom, Float(-1))] {
            let center = UInt32(p.count)
            p.append([0, y, 0]); n.append([0, ny, 0])
            for v in outline { p.append([v.x, y, v.y]); n.append([0, ny, 0]) }
            for i in 0..<count {
                let a = center + 1 + UInt32(i)
                let b = center + 1 + UInt32((i + 1) % count)
                idx += [center, a, b]
            }
        }
        // боковые грани — по прямоугольнику на каждое ребро контура
        for i in 0..<count {
            let a = outline[i], b = outline[(i + 1) % count]
            let e = b - a
            var nn = SIMD3<Float>(e.y, 0, -e.x)
            let len = simd_length(nn)
            if len > 0 { nn /= len }
            let mid = (a + b) / 2
            if simd_dot(SIMD2<Float>(nn.x, nn.z), mid) < 0 { nn = -nn }   // нормаль наружу
            let s = UInt32(p.count)
            p += [[a.x, top, a.y], [b.x, top, b.y], [b.x, bottom, b.y], [a.x, bottom, a.y]]
            n += [nn, nn, nn, nn]
            idx += [s, s + 1, s + 2, s, s + 2, s + 3]
        }
        return mesh(positions: p, normals: n, indices: idx)
    }

    /// Кристалл: двойная пирамида с гранями.
    static func gem(sides: Int, radius r: Float, top: Float, bottom: Float) -> MeshResource {
        var p: [SIMD3<Float>] = [], n: [SIMD3<Float>] = [], idx: [UInt32] = []
        for i in 0..<sides {
            let a0 = Float(i) / Float(sides) * 2 * .pi
            let a1 = Float(i + 1) / Float(sides) * 2 * .pi
            let v0 = SIMD3<Float>(r * cos(a0), 0, r * sin(a0))
            let v1 = SIMD3<Float>(r * cos(a1), 0, r * sin(a1))
            for apex in [SIMD3<Float>(0, top, 0), SIMD3<Float>(0, -bottom, 0)] {
                var nn = simd_normalize(simd_cross(v1 - v0, apex - v0))
                if simd_dot(nn, (v0 + v1 + apex) / 3) < 0 { nn = -nn }
                let s = UInt32(p.count)
                p += [v0, v1, apex]; n += [nn, nn, nn]; idx += [s, s + 1, s + 2]
            }
        }
        return mesh(positions: p, normals: n, indices: idx)
    }

    static func circle(_ r: Float, segments: Int = 40) -> [SIMD2<Float>] {
        (0..<segments).map {
            let a = Float($0) / Float(segments) * 2 * .pi
            return SIMD2<Float>(r * cos(a), r * sin(a))
        }
    }

    static func star(outer: Float, inner: Float, points: Int = 5) -> [SIMD2<Float>] {
        (0..<(points * 2)).map {
            let a = Float($0) / Float(points * 2) * 2 * .pi - .pi / 2
            let r = $0 % 2 == 0 ? outer : inner
            return SIMD2<Float>(r * cos(a), r * sin(a))
        }
    }
}

// MARK: - Материалы (PBR)

enum Mat {
    static func pbr(_ color: UIColor, metallic: Float = 0, roughness: Float = 0.5,
                    emissive: UIColor? = nil, glow: Float = 0, clearcoat: Float = 0) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: color)
        m.metallic = .init(floatLiteral: metallic)
        m.roughness = .init(floatLiteral: roughness)
        if let emissive {
            m.emissiveColor = .init(color: emissive)
            m.emissiveIntensity = glow
        }
        if clearcoat > 0 { m.clearcoat = .init(floatLiteral: clearcoat) }
        return m
    }

    static let gold = UIColor(red: 1.0, green: 0.78, blue: 0.25, alpha: 1)
}

// MARK: - Игровые объекты

enum GameModels {
    /// Монета: золотой диск с выпуклой звездой, стоит на ребре.
    static func coin() -> (root: Entity, visual: Entity) {
        let disk = ModelEntity(mesh: Geo.prism(Geo.circle(0.022), height: 0.005),
                               materials: [Mat.pbr(Mat.gold, metallic: 1, roughness: 0.22)])
        let emboss = ModelEntity(mesh: Geo.prism(Geo.star(outer: 0.013, inner: 0.006), height: 0.0075),
                                 materials: [Mat.pbr(UIColor(red: 0.95, green: 0.65, blue: 0.15, alpha: 1), metallic: 1, roughness: 0.35)])
        disk.addChild(emboss)
        disk.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        return wrap(disk, height: 0.035)
    }

    /// Кристалл: голубой огранённый камень с лёгким свечением.
    static func crystal() -> (root: Entity, visual: Entity) {
        let color = UIColor(red: 0.25, green: 0.8, blue: 1.0, alpha: 1)
        let gem = ModelEntity(mesh: Geo.gem(sides: 6, radius: 0.016, top: 0.03, bottom: 0.02),
                              materials: [Mat.pbr(color, roughness: 0.08, emissive: color, glow: 0.35, clearcoat: 1)])
        return wrap(gem, height: 0.03)
    }

    /// Звезда-бонус: светящаяся золотая звезда.
    static func star() -> (root: Entity, visual: Entity) {
        let yellow = UIColor(red: 1.0, green: 0.88, blue: 0.2, alpha: 1)
        let s = ModelEntity(mesh: Geo.prism(Geo.star(outer: 0.03, inner: 0.013), height: 0.01),
                            materials: [Mat.pbr(yellow, metallic: 0.3, roughness: 0.3, emissive: yellow, glow: 0.9)])
        s.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        return wrap(s, height: 0.045)
    }

    private static func wrap(_ model: Entity, height: Float) -> (root: Entity, visual: Entity) {
        let root = Entity()
        let visual = Entity()
        visual.position.y = height
        visual.addChild(model)
        root.addChild(visual)
        return (root, visual)
    }

    /// Игровое поле: круглая травяная площадка с каменным бортиком. Поверхность травы — y = 0.
    static func board(radius: Float) -> Entity {
        let root = Entity()
        let rim = ModelEntity(mesh: Geo.prism(Geo.circle(radius + 0.018, segments: 72), height: 0.03),
                              materials: [Mat.pbr(UIColor(red: 0.45, green: 0.38, blue: 0.32, alpha: 1), roughness: 0.9)])
        rim.position.y = -0.02
        let grass = ModelEntity(mesh: Geo.prism(Geo.circle(radius, segments: 72), height: 0.01),
                                materials: [Mat.pbr(UIColor(red: 0.33, green: 0.62, blue: 0.28, alpha: 1), roughness: 0.95)])
        grass.position.y = -0.005
        root.addChild(rim)
        root.addChild(grass)
        // светлые «плитки» дорожки — чтобы поле не выглядело однотонным
        for i in 0..<10 {
            let a = Float(i) / 10 * 2 * .pi
            let tile = ModelEntity(mesh: Geo.prism(Geo.circle(0.018, segments: 10), height: 0.004),
                                   materials: [Mat.pbr(UIColor(white: 0.78, alpha: 1), roughness: 0.8)])
            tile.position = [cos(a) * radius * 0.55, 0.001, sin(a) * radius * 0.55]
            root.addChild(tile)
        }
        return root
    }

    // MARK: Запасные модели (если USDZ не скачался при сборке)

    static func fallbackCharacter() -> Entity {
        let root = Entity()
        let body = ModelEntity(mesh: .generateBox(size: [0.05, 0.06, 0.04], cornerRadius: 0.015),
                               materials: [Mat.pbr(.systemOrange, roughness: 0.4)])
        body.position.y = 0.04
        let head = ModelEntity(mesh: .generateSphere(radius: 0.022), materials: [Mat.pbr(.white, roughness: 0.3)])
        head.position.y = 0.09
        for x: Float in [-0.008, 0.008] {
            let eye = ModelEntity(mesh: .generateSphere(radius: 0.004), materials: [Mat.pbr(.black)])
            eye.position = [x, 0.093, 0.02]
            root.addChild(eye)
        }
        root.addChild(body)
        root.addChild(head)
        return root
    }

    static func fallbackBarrel() -> Entity {
        let m = ModelEntity(mesh: Geo.prism(Geo.circle(0.03, segments: 24), height: 0.08),
                            materials: [Mat.pbr(.systemRed, metallic: 0.6, roughness: 0.4)])
        m.position.y = 0.04
        let root = Entity(); root.addChild(m); return root
    }

    static func fallbackRock() -> Entity {
        let m = ModelEntity(mesh: Geo.gem(sides: 7, radius: 0.04, top: 0.05, bottom: 0.0001),
                            materials: [Mat.pbr(.gray, roughness: 0.95)])
        let root = Entity(); root.addChild(m); return root
    }

    static func fallbackChest() -> Entity {
        let m = ModelEntity(mesh: .generateBox(size: [0.1, 0.07, 0.07], cornerRadius: 0.008),
                            materials: [Mat.pbr(UIColor(red: 0.55, green: 0.33, blue: 0.15, alpha: 1), roughness: 0.7)])
        m.position.y = 0.035
        let lock = ModelEntity(mesh: .generateBox(size: [0.02, 0.025, 0.01]), materials: [Mat.pbr(Mat.gold, metallic: 1, roughness: 0.3)])
        lock.position = [0, 0.04, 0.037]
        let root = Entity(); root.addChild(m); root.addChild(lock); return root
    }

    // MARK: Подгонка загруженных моделей

    /// Масштабирует модель до размера size (наибольший габарит, м) и ставит её дном на y = 0.
    static func fitted(_ model: Entity, size: Float) -> Entity {
        let holder = Entity()
        holder.addChild(model)
        var b = model.visualBounds(relativeTo: holder)
        let m = b.extents.max()
        if m > 0.0001 {
            model.scale *= SIMD3<Float>(repeating: size / m)
            b = model.visualBounds(relativeTo: holder)
        }
        model.position += SIMD3<Float>(-b.center.x, -b.min.y, -b.center.z)
        return holder
    }

    /// Мягкие тени на реальной поверхности (iOS 18+).
    static func enableShadows(_ entity: Entity) {
        if #available(iOS 18.0, *) {
            if entity.components.has(ModelComponent.self) {
                entity.components.set(GroundingShadowComponent(castsShadow: true))
            }
            for child in entity.children { enableShadows(child) }
        }
    }
}
