import ARKit
import Combine
import RealityKit
import SwiftUI

enum GamePhase: Equatable {
    case menu, placing, playing, paused, levelComplete, gameOver, victory
}

enum ItemKind {
    case coin, crystal, star

    var points: Int {
        switch self {
        case .coin: return 10
        case .crystal: return 25
        case .star: return 50
        }
    }
    var sound: String {
        switch self {
        case .coin: return "coin"
        case .crystal: return "crystal"
        case .star: return "star"
        }
    }
}

/// Параметры уровня: чем выше уровень, тем больше предметов, бочек и меньше времени.
struct LevelConfig {
    let coins: Int, crystals: Int, stars: Int, barrels: Int, rocks: Int
    let time: Double
    let barrelSpeed: Float

    static func forLevel(_ n: Int) -> LevelConfig {
        switch n {
        case 1: return LevelConfig(coins: 6, crystals: 3, stars: 1, barrels: 1, rocks: 3, time: 60, barrelSpeed: 0.07)
        case 2: return LevelConfig(coins: 7, crystals: 4, stars: 1, barrels: 2, rocks: 4, time: 55, barrelSpeed: 0.09)
        default: return LevelConfig(coins: 8, crystals: 5, stars: 2, barrels: 3, rocks: 5, time: 50, barrelSpeed: 0.11)
        }
    }
}

/// Игровая логика: AR-сессия, размещение поля, игровой цикл, очки, жизни, уровни.
final class GameController: NSObject, ObservableObject, ARSessionDelegate {
    let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)

    @Published private(set) var phase: GamePhase = .menu
    @Published private(set) var level = 1
    @Published private(set) var score = 0
    @Published private(set) var lives = 3
    @Published private(set) var secondsLeft = 60
    @Published private(set) var collected = 0
    @Published private(set) var goal = 9
    @Published private(set) var chestVisible = false
    @Published private(set) var canPlace = false
    @Published private(set) var levelBonus = 0
    @Published private(set) var endReason = ""
    @Published private(set) var bestScore = UserDefaults.standard.integer(forKey: "bestScore")
    @Published var message: String?

    static let maxLevel = 3
    let boardRadius: Float = 0.32           // радиус поля, м
    private let characterSpeed: Float = 0.16 // м/с

    // сцена
    private var preview: AnchorEntity?
    private var lastPlacement: simd_float4x4?
    private var boardAnchor: AnchorEntity?
    private var board: Entity?
    private var levelRoot: Entity?
    private var character: Entity?
    private var characterVisual: Entity?
    private var chest: Entity?

    // игровое состояние
    private struct Item { let root: Entity; let visual: Entity; let kind: ItemKind; let baseY: Float; let phase: Float }
    private struct Barrel { let entity: Entity; let a: SIMD3<Float>; let b: SIMD3<Float>; let speed: Float; var t: Float; var dir: Float }
    private struct Obstacle { let entity: Entity; let radius: Float }
    private var items: [Item] = []
    private var barrels: [Barrel] = []
    private var obstacles: [Obstacle] = []
    private var target: SIMD3<Float>?
    private var remaining: Double = 60
    private var invulnerable: Double = 0
    private var clock: Double = 0
    private var walkPhase: Float = 0

    private var prototypes: [String: Entity] = [:]
    private var updateSub: Cancellable?
    private var cancellables = Set<AnyCancellable>()
    private var started = false

    // MARK: - Запуск AR

    func start() {
        guard !started else { return }
        started = true

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal]
        config.environmentTexturing = .automatic
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) {
            config.frameSemantics.insert(.personSegmentationWithDepth)
        }
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
            arView.environment.sceneUnderstanding.options.insert(.occlusion)
        }
        arView.session.delegate = self
        arView.session.run(config)

        let coaching = ARCoachingOverlayView()
        coaching.session = arView.session
        coaching.goal = .horizontalPlane
        coaching.activatesAutomatically = true
        coaching.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        coaching.frame = arView.bounds
        arView.addSubview(coaching)

        arView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))

        // игровой цикл: вызывается каждый кадр
        updateSub = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            self?.tick(event.deltaTime)
        }
        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in self?.pause() }
            .store(in: &cancellables)

        preloadModels()
    }

    /// Асинхронная загрузка USDZ-моделей из папки Models.
    private func preloadModels() {
        for name in ["robot", "ph_chest", "ph_barrel", "ph_rocks", "ph_stump"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "Models")
                    ?? Bundle.main.url(forResource: name, withExtension: "usdz") else { continue }
            Entity.loadAsync(contentsOf: url)
                .receive(on: DispatchQueue.main)
                .sink(receiveCompletion: { result in
                    if case .failure(let e) = result { print("load \(name):", e) }
                }, receiveValue: { [weak self] entity in
                    self?.prototypes[name] = entity
                })
                .store(in: &cancellables)
        }
    }

    private func model(_ name: String, size: Float, fallback: () -> Entity) -> Entity {
        let m: Entity
        if name == "ph_rocks", let proto = prototypes[name], let rock = Self.randomPart(of: proto) {
            // в наборе Poly Haven много камней — берём один случайный
            m = GameModels.fitted(rock, size: size)
        } else if let proto = prototypes[name] {
            m = GameModels.fitted(proto.clone(recursive: true), size: size)
        } else {
            m = GameModels.fitted(fallback(), size: size)
        }
        GameModels.enableShadows(m)
        return m
    }

    /// Отдельная деталь модели (сущность с сеткой) — копия без родительских смещений.
    private static func randomPart(of entity: Entity) -> Entity? {
        var parts: [Entity] = []
        func walk(_ e: Entity) {
            if e.components.has(ModelComponent.self) { parts.append(e) }
            e.children.forEach(walk)
        }
        walk(entity)
        guard let pick = parts.randomElement() else { return nil }
        let copy = pick.clone(recursive: false)
        copy.transform = Transform()
        return copy
    }

    // MARK: - Управление фазами игры

    func beginPlacing() {
        boardAnchor?.removeFromParent()
        boardAnchor = nil
        board = nil
        levelRoot = nil
        phase = .placing
    }

    func pause() {
        guard phase == .playing else { return }
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        phase = .playing
    }

    func restart() {
        guard board != nil else { beginPlacing(); return }
        score = 0
        lives = 3
        level = 1
        startLevel(1)
    }

    func nextLevel() {
        level += 1
        startLevel(level)
    }

    func backToMenu() {
        boardAnchor?.removeFromParent()
        boardAnchor = nil
        board = nil
        levelRoot = nil
        preview?.isEnabled = false
        phase = .menu
    }

    // MARK: - Касания

    @objc private func handleTap(_ gr: UITapGestureRecognizer) {
        let point = gr.location(in: arView)
        switch phase {
        case .placing:
            if let m = lastPlacement { placeBoard(at: m) }
        case .playing:
            if let p = boardPoint(from: point) { target = p }
        default:
            break
        }
    }

    /// Точка на поле под пальцем: пересечение луча из камеры с плоскостью поля.
    private func boardPoint(from screen: CGPoint) -> SIMD3<Float>? {
        guard let board, let ray = arView.ray(through: screen) else { return nil }
        let planeY = board.position(relativeTo: nil).y
        guard ray.direction.y < -0.0001 else { return nil }
        let t = (planeY - ray.origin.y) / ray.direction.y
        guard t > 0 else { return nil }
        let world = ray.origin + ray.direction * t
        var local = board.convert(position: world, from: nil)
        local.y = 0
        let r = simd_length(SIMD2<Float>(local.x, local.z))
        let maxR = boardRadius - 0.03
        if r > maxR { local.x *= maxR / r; local.z *= maxR / r }
        return local
    }

    // MARK: - Размещение поля

    private func updatePreview() {
        let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
        let result = arView.raycast(from: center, allowing: .existingPlaneGeometry, alignment: .horizontal).first
            ?? arView.raycast(from: center, allowing: .estimatedPlane, alignment: .horizontal).first
        guard let result else {
            preview?.isEnabled = false
            lastPlacement = nil
            if canPlace { canPlace = false }
            return
        }
        if preview == nil {
            var mat = UnlitMaterial(color: .white)
            mat.blending = .transparent(opacity: 0.35)
            let ring = ModelEntity(mesh: .generatePlane(width: boardRadius * 2, depth: boardRadius * 2,
                                                        cornerRadius: boardRadius), materials: [mat])
            let anchor = AnchorEntity(world: SIMD3<Float>(0, 0, 0))
            anchor.addChild(ring)
            arView.scene.addAnchor(anchor)
            preview = anchor
        }
        preview?.isEnabled = true
        preview?.setTransformMatrix(result.worldTransform, relativeTo: nil)
        lastPlacement = result.worldTransform
        if !canPlace { canPlace = true }
    }

    private func placeBoard(at transform: simd_float4x4) {
        preview?.isEnabled = false
        let anchor = AnchorEntity(world: transform)
        let b = GameModels.board(radius: boardRadius)
        GameModels.enableShadows(b)
        anchor.addChild(b)
        arView.scene.addAnchor(anchor)
        boardAnchor = anchor
        board = b
        SoundPlayer.shared.play("place")
        score = 0
        lives = 3
        level = 1
        startLevel(1)
    }

    // MARK: - Уровень

    private func startLevel(_ n: Int) {
        guard let board else { return }
        levelRoot?.removeFromParent()
        let root = Entity()
        board.addChild(root)
        levelRoot = root

        let cfg = LevelConfig.forLevel(n)
        items = []; barrels = []; obstacles = []
        chest = nil; chestVisible = false
        collected = 0
        goal = cfg.coins + cfg.crystals
        remaining = cfg.time
        secondsLeft = Int(cfg.time)
        invulnerable = 0
        target = nil

        // персонаж в центре поля
        let hero = Entity()
        let visual = model("robot", size: 0.12, fallback: GameModels.fallbackCharacter)
        hero.addChild(visual)
        root.addChild(hero)
        character = hero
        characterVisual = visual

        var occupied: [(SIMD3<Float>, Float)] = [([0, 0, 0], 0.08)]

        // неподвижные препятствия: камни и пни
        for i in 0..<cfg.rocks {
            guard let p = freeSpot(&occupied, radius: 0.05, minR: 0.1) else { continue }
            let e = i % 2 == 0
                ? model("ph_rocks", size: 0.09, fallback: GameModels.fallbackRock)
                : model("ph_stump", size: 0.085, fallback: GameModels.fallbackRock)
            e.position = p
            e.orientation = simd_quatf(angle: Float.random(in: 0...(2 * .pi)), axis: [0, 1, 0])
            root.addChild(e)
            let ext = e.visualBounds(relativeTo: root).extents
            obstacles.append(Obstacle(entity: e, radius: max(ext.x, ext.z) * 0.42))
        }

        // предметы для сбора
        func addItem(_ kind: ItemKind) {
            guard let p = freeSpot(&occupied, radius: 0.035, minR: 0.06) else { return }
            let made: (root: Entity, visual: Entity)
            switch kind {
            case .coin: made = GameModels.coin()
            case .crystal: made = GameModels.crystal()
            case .star: made = GameModels.star()
            }
            made.root.position = p
            GameModels.enableShadows(made.root)
            root.addChild(made.root)
            items.append(Item(root: made.root, visual: made.visual, kind: kind,
                              baseY: made.visual.position.y, phase: Float.random(in: 0...6)))
        }
        for _ in 0..<cfg.coins { addItem(.coin) }
        for _ in 0..<cfg.crystals { addItem(.crystal) }
        for _ in 0..<cfg.stars { addItem(.star) }
        goal = items.filter { $0.kind != .star }.count

        // катящиеся бочки: ездят по хордам поля туда-обратно
        for i in 0..<cfg.barrels {
            let base = Float(i) / Float(max(cfg.barrels, 1)) * .pi + Float.random(in: 0...0.6)
            let R = boardRadius - 0.06
            let a = SIMD3<Float>(R * cos(base), 0, R * sin(base))
            let b = SIMD3<Float>(R * cos(base + .pi + 0.5), 0, R * sin(base + .pi + 0.5))
            let e = model("ph_barrel", size: 0.08, fallback: GameModels.fallbackBarrel)
            e.position = a
            root.addChild(e)
            barrels.append(Barrel(entity: e, a: a, b: b, speed: cfg.barrelSpeed,
                                  t: Float(i) * 0.37, dir: 1))
        }

        phase = .playing
        show("Уровень \(n): соберите \(goal) предметов")
        SoundPlayer.shared.play("start")
    }

    /// Случайная свободная точка на поле, не ближе radius к занятым точкам.
    private func freeSpot(_ occupied: inout [(SIMD3<Float>, Float)], radius: Float, minR: Float) -> SIMD3<Float>? {
        for _ in 0..<80 {
            let a = Float.random(in: 0...(2 * .pi))
            let r = Float.random(in: minR...(boardRadius - 0.04))
            let p = SIMD3<Float>(r * cos(a), 0, r * sin(a))
            if occupied.allSatisfy({ distXZ($0.0, p) > $0.1 + radius }) {
                occupied.append((p, radius))
                return p
            }
        }
        return nil
    }

    // MARK: - Игровой цикл

    private func tick(_ dt: TimeInterval) {
        clock += dt
        switch phase {
        case .placing:
            updatePreview()
            return
        case .playing:
            break
        default:
            animateIdle()
            return
        }
        guard let character else { return }
        let fdt = Float(dt)

        // таймер
        remaining -= dt
        let s = max(0, Int(ceil(remaining)))
        if s != secondsLeft { secondsLeft = s }
        if remaining <= 0 { endGame("Время вышло"); return }

        // движение персонажа к точке касания
        var pos = character.position
        if let tgt = target {
            let d = tgt - pos
            let dist = simd_length(SIMD2<Float>(d.x, d.z))
            if dist < 0.004 {
                target = nil
            } else {
                let dir = SIMD3<Float>(d.x / dist, 0, d.z / dist)
                pos += dir * min(dist, characterSpeed * fdt)
                character.orientation = simd_quatf(angle: atan2(dir.x, dir.z), axis: [0, 1, 0])
                walkPhase += fdt * 14
            }
        }
        pos = resolveObstacles(pos)
        character.position = pos
        characterVisual?.position.y = target == nil ? 0 : abs(sin(walkPhase)) * 0.008

        animateIdle()

        // сбор предметов: касание по расстоянию
        if let i = items.firstIndex(where: { distXZ($0.root.position, pos) < 0.045 }) {
            collect(at: i)
        }

        // бочки
        for i in barrels.indices {
            let len = max(simd_length(barrels[i].b - barrels[i].a), 0.01)
            barrels[i].t += barrels[i].dir * barrels[i].speed * fdt / len
            if barrels[i].t > 1 { barrels[i].t = 1; barrels[i].dir = -1 }
            if barrels[i].t < 0 { barrels[i].t = 0; barrels[i].dir = 1 }
            let p = barrels[i].a + (barrels[i].b - barrels[i].a) * barrels[i].t
            barrels[i].entity.position = p
            barrels[i].entity.orientation = simd_quatf(angle: Float(clock) * 3, axis: [0, 1, 0])
            if invulnerable <= 0 && distXZ(p, pos) < 0.055 {
                hit(from: p)
                if phase != .playing { return }
            }
        }

        // мигание после удара
        if invulnerable > 0 {
            invulnerable -= dt
            characterVisual?.isEnabled = invulnerable <= 0 || Int(invulnerable * 10) % 2 == 0
        }

        // сундук — цель уровня
        if chestVisible, let chest, distXZ(chest.position, character.position) < 0.07 {
            completeLevel()
        }
    }

    /// Вращение и покачивание предметов.
    private func animateIdle() {
        let t = Float(clock)
        for item in items {
            item.root.orientation = simd_quatf(angle: t * 2 + item.phase, axis: [0, 1, 0])
            item.visual.position.y = item.baseY + sin(t * 3 + item.phase) * 0.004
        }
    }

    /// Персонаж не проходит сквозь камни и не выходит за край поля.
    private func resolveObstacles(_ p: SIMD3<Float>) -> SIMD3<Float> {
        var pos = p
        for o in obstacles {
            let d = SIMD2<Float>(pos.x - o.entity.position.x, pos.z - o.entity.position.z)
            let len = simd_length(d)
            let minD = o.radius + 0.03
            if len < minD && len > 0.0001 {
                let push = d / len * minD
                pos.x = o.entity.position.x + push.x
                pos.z = o.entity.position.z + push.y
            }
        }
        let r = simd_length(SIMD2<Float>(pos.x, pos.z))
        let maxR = boardRadius - 0.03
        if r > maxR { pos.x *= maxR / r; pos.z *= maxR / r }
        return pos
    }

    // MARK: - События

    private func collect(at index: Int) {
        let item = items.remove(at: index)
        score += item.kind.points
        SoundPlayer.shared.play(item.kind.sound)
        if item.kind == .star {
            remaining += 10
            show("+10 секунд!")
        } else {
            collected += 1
        }
        popText("+\(item.kind.points)", at: item.root.position, color: item.kind == .crystal ? .cyan : .yellow)
        var t = item.root.transform
        t.scale *= 1.8
        item.root.move(to: t, relativeTo: item.root.parent, duration: 0.18, timingFunction: .easeOut)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { item.root.removeFromParent() }

        if collected >= goal && !chestVisible { spawnChest() }
    }

    private func hit(from p: SIMD3<Float>) {
        guard let character else { return }
        lives -= 1
        invulnerable = 1.5
        target = nil
        SoundPlayer.shared.play("hit")
        // отбрасываем персонажа от бочки
        var away = character.position - p
        away.y = 0
        let len = simd_length(away)
        if len > 0.0001 { character.position = resolveObstacles(character.position + away / len * 0.05) }
        if lives <= 0 {
            endGame("Закончились жизни")
        } else {
            show("Осторожно, бочка! Осталось жизней: \(lives)")
        }
    }

    private func spawnChest() {
        guard let root = levelRoot, let character else { return }
        var occupied: [(SIMD3<Float>, Float)] = obstacles.map { ($0.entity.position, $0.radius) }
        occupied.append((character.position, 0.15))
        let p = freeSpot(&occupied, radius: 0.06, minR: 0.08) ?? [0, 0, -0.2]
        let c = model("ph_chest", size: 0.11, fallback: GameModels.fallbackChest)
        c.position = p
        // сундук смотрит на персонажа
        let d = character.position - p
        c.orientation = simd_quatf(angle: atan2(d.x, d.z), axis: [0, 1, 0])
        c.scale = [0.01, 0.01, 0.01]
        root.addChild(c)
        var t = c.transform
        t.scale = [1, 1, 1]
        c.move(to: t, relativeTo: root, duration: 0.5, timingFunction: .easeOut)
        chest = c
        chestVisible = true
        SoundPlayer.shared.play("chest")
        show("Появился сундук! Доберитесь до него")
    }

    private func completeLevel() {
        target = nil
        chestVisible = false
        levelBonus = 100 + Int(remaining) * 5
        score += levelBonus
        SoundPlayer.shared.play("win")
        saveBest()
        phase = level >= Self.maxLevel ? .victory : .levelComplete
    }

    private func endGame(_ reason: String) {
        target = nil
        endReason = reason
        characterVisual?.isEnabled = true
        SoundPlayer.shared.play("lose")
        saveBest()
        phase = .gameOver
    }

    private func saveBest() {
        if score > bestScore {
            bestScore = score
            UserDefaults.standard.set(score, forKey: "bestScore")
        }
    }

    /// Всплывающий текст «+10» над собранным предметом.
    private func popText(_ text: String, at p: SIMD3<Float>, color: UIColor) {
        guard let root = levelRoot, let board else { return }
        let mesh = MeshResource.generateText(text, extrusionDepth: 0.002,
                                             font: .systemFont(ofSize: 0.03, weight: .heavy),
                                             containerFrame: .zero, alignment: .center,
                                             lineBreakMode: .byWordWrapping)
        let label = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: color)])
        let w = label.visualBounds(relativeTo: nil).extents.x
        let holder = Entity()
        label.position.x = -w / 2
        holder.addChild(label)
        holder.position = p + [0, 0.06, 0]
        let cam = board.convert(position: arView.cameraTransform.translation, from: nil)
        holder.orientation = simd_quatf(angle: atan2(cam.x - p.x, cam.z - p.z), axis: [0, 1, 0])
        root.addChild(holder)
        var t = holder.transform
        t.translation.y += 0.06
        holder.move(to: t, relativeTo: root, duration: 0.7, timingFunction: .easeOut)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { holder.removeFromParent() }
    }

    func show(_ text: String) {
        message = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.message == text { self?.message = nil }
        }
    }

    // MARK: - ARSessionDelegate

    func session(_ session: ARSession, didFailWithError error: Error) {
        show("Ошибка AR: \(error.localizedDescription)")
    }
}

func distXZ(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
    simd_length(SIMD2<Float>(a.x - b.x, a.z - b.z))
}
