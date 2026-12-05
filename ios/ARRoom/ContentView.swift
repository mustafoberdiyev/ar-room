import RealityKit
import SwiftUI

struct ARViewContainer: UIViewRepresentable {
    let controller: ARController

    func makeUIView(context: Context) -> ARView {
        controller.start()
        return controller.arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var ar = ARController()

    var body: some View {
        ZStack {
            ARViewContainer(controller: ar)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                topBar
                Spacer()
                if ar.selected != nil { editBar }
                catalogBar
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if let toast = ar.toast {
                Text(toast)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .transition(.opacity)
            }
            if ar.isLoading {
                ProgressView().scaleEffect(1.4)
                    .padding(20)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: ar.toast)
        .animation(.easeInOut(duration: 0.2), value: ar.selected != nil)
    }

    // MARK: Верхняя панель: статус + сетка плоскостей + снимок

    private var statusText: String {
        if !ar.planesFound { return "Медленно ведите камерой по полу" }
        if ar.selected != nil { return "Тяните — двигать, два пальца — поворот и масштаб" }
        if ar.placedCount == 0 { return "Коснитесь поверхности, чтобы поставить модель" }
        return "Объектов: \(ar.placedCount). Тап по объекту — выбрать"
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            Label(statusText, systemImage: ar.planesFound ? "checkmark.circle.fill" : "viewfinder")
                .font(.footnote.weight(.medium))
                .lineLimit(2)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
            Spacer(minLength: 0)
            roundButton(ar.showPlanes ? "square.grid.3x3.fill" : "square.grid.3x3") { ar.showPlanes.toggle() }
            if ar.placedCount > 0 {
                roundButton("trash.slash") { ar.removeAll() }
            }
            roundButton("camera.fill") { ar.takeScreenshot() }
        }
    }

    // MARK: Панель редактирования выбранного объекта

    private var editBar: some View {
        HStack(spacing: 6) {
            toolButton("rotate.left", "Влево") { ar.rotateSelected(degrees: 15) }
            toolButton("rotate.right", "Вправо") { ar.rotateSelected(degrees: -15) }
            toolButton("minus.magnifyingglass", "Меньше") { ar.scaleSelected(by: 1 / 1.1) }
            toolButton("plus.magnifyingglass", "Больше") { ar.scaleSelected(by: 1.1) }
            toolButton("trash", "Удалить", tint: .red) { ar.deleteSelected() }
            toolButton("xmark", "Готово") { ar.select(nil) }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: Каталог

    private var catalogBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(ar.catalog) { item in
                    let chosen = item.id == ar.chosenItemID
                    Button {
                        ar.chosenItemID = item.id
                        ar.show("«\(item.title)»: коснитесь поверхности")
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 26))
                                .frame(width: 44, height: 36)
                            Text(item.title)
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                        }
                        .frame(width: 76, height: 76)
                        .foregroundStyle(chosen ? Color.white : Color.primary)
                        .background(chosen ? Color.accentColor : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 14))
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: Кнопки

    private func roundButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func toolButton(_ symbol: String, _ title: String, tint: Color = .primary,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 46)
        }
        .buttonStyle(.plain)
    }
}
