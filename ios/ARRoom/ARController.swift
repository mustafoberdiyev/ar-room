import ARKit
import Combine
import Photos
import RealityKit
import SwiftUI

/// Вся AR-логика: сессия ARKit, поиск плоскостей, размещение, выбор, трансформации, скриншот.
final class ARController: NSObject, ObservableObject, ARSessionDelegate {
    let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)

    @Published var catalog: [CatalogItem] = Catalog.available
    @Published var chosenItemID: String? = Catalog.available.first?.id   // что ставим по тапу
    @Published private(set) var selected: ModelEntity?   // выбранный объект в сцене
    @Published private(set) var placedCount = 0
    @Published private(set) var planesFound = false
    @Published private(set) var isLoading = false
    @Published var showPlanes = true { didSet { planeEntities.values.forEach { $0.isEnabled = showPlanes } } }
    @Published var toast: String?

    private var placedAnchors: [AnchorEntity] = []
    private var planeEntities: [UUID: ModelEntity] = [:]
    private var prototypes: [String: Entity] = [:]     // загруженные USDZ (кэш, ставим клоны)
    private var cancellables = Set<AnyCancellable>()
    private var started = false

    // MARK: - Сессия

    func start() {
        guard !started else { return }
        started = true

        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal]
        config.environmentTexturing = .automatic
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) {
            config.frameSemantics.insert(.personSegmentationWithDepth)   // люди перекрывают мебель
        }
        // LiDAR (iPhone Pro): сетка комнаты — реальные предметы перекрывают виртуальные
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
    }

    // MARK: - Плоскости (полупрозрачная подсветка найденных поверхностей)

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        for case let plane as ARPlaneAnchor in anchors where plane.alignment == .horizontal {
            var material = UnlitMaterial(color: .white)
            material.blending = .transparent(opacity: 0.18)
            let model = ModelEntity(mesh: .generatePlane(width: 0.1, depth: 0.1), materials: [material])
            model.isEnabled = showPlanes
            let anchor = AnchorEntity(anchor: plane)
            anchor.addChild(model)
            arView.scene.addAnchor(anchor)
            planeEntities[plane.identifier] = model
            update(model, with: plane)
            if !planesFound { planesFound = true }
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        for case let plane as ARPlaneAnchor in anchors {
            if let model = planeEntities[plane.identifier] { update(model, with: plane) }
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        for anchor in anchors {
            if let model = planeEntities.removeValue(forKey: anchor.identifier) {
                model.anchor?.removeFromParent()
            }
        }
    }

    private func update(_ model: ModelEntity, with plane: ARPlaneAnchor) {
        let ext = plane.planeExtent
        model.model?.mesh = .generatePlane(width: max(ext.width, 0.01), depth: max(ext.height, 0.01), cornerRadius: 0.03)
        model.position = plane.center
        model.orientation = simd_quatf(angle: ext.rotationOnYAxis, axis: [0, 1, 0])
    }

    // MARK: - Тап: выбрать объект или поставить новый

    @objc private func handleTap(_ gr: UITapGestureRecognizer) {
        let point = gr.location(in: arView)

        if let hit = arView.entity(at: point), let item = placedItem(containing: hit) {
            select(item)
            return
        }

        let result = arView.raycast(from: point, allowing: .existingPlaneGeometry, alignment: .horizontal).first
            ?? arView.raycast(from: point, allowing: .estimatedPlane, alignment: .horizontal).first
        guard let result else {
            if selected != nil { select(nil) } else { show("Наведите на пол или стол") }
            return
        }
        guard let item = catalog.first(where: { $0.id == chosenItemID }) else {
            show("Выберите модель в каталоге")
            return
        }
        place(item, at: result.worldTransform)
    }

    private func placedItem(containing entity: Entity) -> ModelEntity? {
        var e: Entity? = entity
        while let cur = e {
            if cur.name.hasPrefix("item:"), let m = cur as? ModelEntity { return m }
            e = cur.parent
        }
        return nil
    }

    // MARK: - Размещение

    private func place(_ item: CatalogItem, at transform: simd_float4x4) {
        makeModel(for: item) { [weak self] model in
            guard let self, let model else { self?.show("Не удалось загрузить модель"); return }

            let container = ModelEntity()          // контейнер: жесты, коллизия, рамка выбора
            container.name = "item:\(item.id)"
            container.addChild(model)
            Self.normalize(model, in: container, targetSize: item.targetSize)

            let b = model.visualBounds(relativeTo: container)
            container.collision = CollisionComponent(shapes: [
                ShapeResource.generateBox(size: b.extents).offsetBy(translation: b.center)
            ])
            container.addChild(Self.selectionRing(width: b.extents.x, depth: b.extents.z))

            let anchor = AnchorEntity(world: transform)
            anchor.addChild(container)
            self.arView.scene.addAnchor(anchor)

            // разворачиваем лицевой стороной (+Z) к камере
            let cam = self.arView.cameraTransform.translation
            let p = anchor.position(relativeTo: nil)
            container.orientation = simd_quatf(angle: atan2(cam.x - p.x, cam.z - p.z), axis: [0, 1, 0])

            self.arView.installGestures([.translation, .rotation, .scale], for: container)
            for anim in model.availableAnimations { model.playAnimation(anim.repeat()) }
            Self.enableGroundingShadows(model)

            self.placedAnchors.append(anchor)
            self.placedCount = self.placedAnchors.count
            // после первой расстановки прячем подсветку пола — сцена выглядит естественнее
            if self.placedCount == 1 && self.showPlanes { self.showPlanes = false }
            self.select(container)
        }
    }

    private func makeModel(for item: CatalogItem, completion: @escaping (Entity?) -> Void) {
        if let proto = prototypes[item.id] {
            completion(proto.clone(recursive: true))
            return
        }
        guard let url = item.usdzURL else {
            completion(item.fallback?())
            return
        }
        do {
            isLoading = true
            Entity.loadAsync(contentsOf: url)
                .receive(on: DispatchQueue.main)
                .sink(receiveCompletion: { [weak self] result in
                    self?.isLoading = false
                    if case .failure(let error) = result {
                        print("USDZ load error:", error)
                        completion(nil)
                    }
                }, receiveValue: { [weak self] entity in
                    self?.prototypes[item.id] = entity
                    completion(entity.clone(recursive: true))
                })
                .store(in: &cancellables)
        }
    }

    /// Мягкая тень под объектом на реальном полу (iOS 18+).
    private static func enableGroundingShadows(_ entity: Entity) {
        if #available(iOS 18.0, *) {
            if entity.components.has(ModelComponent.self) {
                entity.components.set(GroundingShadowComponent(castsShadow: true))
            }
            for child in entity.children { enableGroundingShadows(child) }
        }
    }

    /// Масштабирует модель до targetSize (наибольший габарит) и ставит её дном на y = 0, по центру.
    private static func normalize(_ model: Entity, in container: Entity, targetSize: Float?) {
        var b = model.visualBounds(relativeTo: container)
        if let target = targetSize, b.extents.max() > 0.0001 {
            model.scale *= SIMD3<Float>(repeating: target / b.extents.max())
            b = model.visualBounds(relativeTo: container)
        }
        model.position += SIMD3<Float>(-b.center.x, -b.min.y, -b.center.z)
    }

    private static func selectionRing(width: Float, depth: Float) -> ModelEntity {
        var material = UnlitMaterial(color: .systemBlue)
        material.blending = .transparent(opacity: 0.35)
        let w = max(width, 0.1) * 1.15, d = max(depth, 0.1) * 1.15
        let ring = ModelEntity(mesh: .generatePlane(width: w, depth: d, cornerRadius: min(w, d) * 0.2),
                               materials: [material])
        ring.name = "selection"
        ring.position.y = 0.004
        ring.isEnabled = false
        return ring
    }

    // MARK: - Выбор и действия над выбранным

    func select(_ entity: ModelEntity?) {
        selected?.findEntity(named: "selection")?.isEnabled = false
        selected = entity
        entity?.findEntity(named: "selection")?.isEnabled = true
    }

    func rotateSelected(degrees: Float) {
        guard let e = selected else { return }
        e.orientation = simd_quatf(angle: degrees * .pi / 180, axis: [0, 1, 0]) * e.orientation
    }

    func scaleSelected(by factor: Float) {
        guard let e = selected else { return }
        let s = min(max(e.scale.x * factor, 0.2), 5)
        e.scale = SIMD3<Float>(repeating: s)
    }

    func deleteSelected() {
        guard let e = selected, let anchor = e.anchor as? AnchorEntity else { return }
        select(nil)
        anchor.removeFromParent()
        placedAnchors.removeAll { $0 === anchor }
        placedCount = placedAnchors.count
    }

    func removeAll() {
        select(nil)
        placedAnchors.forEach { $0.removeFromParent() }
        placedAnchors.removeAll()
        placedCount = 0
    }

    // MARK: - Скриншот в «Фото»

    func takeScreenshot() {
        // на снимке не нужны служебные подсветки
        let ring = selected?.findEntity(named: "selection")
        ring?.isEnabled = false
        planeEntities.values.forEach { $0.isEnabled = false }

        arView.snapshot(saveToHDR: false) { [weak self] image in
            guard let self else { return }
            ring?.isEnabled = true
            self.planeEntities.values.forEach { $0.isEnabled = self.showPlanes }
            guard let image else { self.show("Не удалось сделать снимок"); return }
            self.save(image)
        }
    }

    private func save(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self.show("Нет доступа к «Фото» — разрешите в Настройках") }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }) { ok, _ in
                DispatchQueue.main.async { self.show(ok ? "Снимок сохранён в «Фото»" : "Ошибка сохранения") }
            }
        }
    }

    // MARK: - Подсказки

    func show(_ text: String) {
        toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.toast == text { self?.toast = nil }
        }
    }
}
