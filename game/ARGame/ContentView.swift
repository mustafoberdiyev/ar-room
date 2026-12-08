import RealityKit
import SwiftUI

struct ARViewContainer: UIViewRepresentable {
    let game: GameController

    func makeUIView(context: Context) -> ARView {
        game.start()
        return game.arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var game = GameController()

    var body: some View {
        ZStack {
            ARViewContainer(game: game)
                .ignoresSafeArea()

            switch game.phase {
            case .menu:
                menu
            case .placing:
                placingHint
            case .playing:
                hud
            case .paused:
                hud
                card {
                    title("Пауза", icon: "pause.circle.fill", color: .blue)
                    stat("Счёт", "\(game.score)")
                    primary("Продолжить", icon: "play.fill") { game.resume() }
                    secondary("Начать заново", icon: "arrow.counterclockwise") { game.restart() }
                    secondary("Переставить поле", icon: "move.3d") { game.beginPlacing() }
                    secondary("В главное меню", icon: "house") { game.backToMenu() }
                }
            case .levelComplete:
                card {
                    title("Уровень \(game.level) пройден!", icon: "checkmark.seal.fill", color: .green)
                    stat("Бонус за сундук и время", "+\(game.levelBonus)")
                    stat("Счёт", "\(game.score)")
                    primary("Уровень \(game.level + 1)", icon: "arrow.right") {
                        SoundPlayer.shared.play("start")
                        game.nextLevel()
                    }
                }
            case .gameOver:
                card {
                    title("Игра окончена", icon: "xmark.octagon.fill", color: .red)
                    Text(game.endReason).font(.headline).foregroundStyle(.secondary)
                    stat("Счёт", "\(game.score)")
                    stat("Рекорд", "\(game.bestScore)")
                    primary("Играть снова", icon: "arrow.counterclockwise") { game.restart() }
                    secondary("В главное меню", icon: "house") { game.backToMenu() }
                }
            case .victory:
                card {
                    title("Победа!", icon: "trophy.fill", color: .yellow)
                    Text("Все \(GameController.maxLevel) уровня пройдены").font(.headline).foregroundStyle(.secondary)
                    stat("Бонус за последний уровень", "+\(game.levelBonus)")
                    stat("Итоговый счёт", "\(game.score)")
                    stat("Рекорд", "\(game.bestScore)")
                    primary("Играть снова", icon: "arrow.counterclockwise") { game.restart() }
                    secondary("В главное меню", icon: "house") { game.backToMenu() }
                }
            }

            if let msg = game.message, game.phase == .playing {
                VStack {
                    Spacer()
                    Text(msg)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 40)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: game.phase)
        .animation(.easeInOut(duration: 0.2), value: game.message)
    }

    // MARK: Главное меню

    private var menu: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.cyan)
                Text("Кристальный квест")
                    .font(.largeTitle.weight(.heavy))
                Text("AR-игра: соберите сокровища на столе или полу вашей комнаты")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 10) {
                    rule("hand.tap.fill", .white, "Коснитесь поля — робот пойдёт в эту точку")
                    rule("circle.fill", .yellow, "Монета — 10 очков")
                    rule("diamond.fill", .cyan, "Кристалл — 25 очков")
                    rule("star.fill", .orange, "Звезда — 50 очков и +10 секунд")
                    rule("cylinder.fill", .red, "Бочка — минус жизнь, камни не пускают")
                    rule("shippingbox.fill", .brown, "Соберите всё и дойдите до сундука")
                }
                .padding(14)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                if game.bestScore > 0 {
                    Label("Рекорд: \(game.bestScore)", systemImage: "trophy.fill")
                        .font(.headline)
                }
                primary("Играть", icon: "play.fill") {
                    SoundPlayer.shared.play("start")
                    game.beginPlacing()
                }
            }
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
            .padding(20)
        }
    }

    private func rule(_ icon: String, _ color: Color, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 24)
            Text(text).font(.subheadline)
        }
    }

    // MARK: Размещение поля

    private var placingHint: some View {
        VStack {
            Spacer()
            VStack(spacing: 8) {
                Image(systemName: game.canPlace ? "hand.tap.fill" : "viewfinder")
                    .font(.system(size: 30))
                Text(game.canPlace
                     ? "Коснитесь экрана, чтобы поставить игровое поле"
                     : "Наведите камеру на стол или пол и медленно поводите телефоном")
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
            .padding(20)
        }
    }

    // MARK: Игровой интерфейс

    private var hud: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                pill("flag.fill", "Ур. \(game.level)")
                pill("star.circle.fill", "\(game.score)")
                pill("timer", "\(game.secondsLeft)", color: game.secondsLeft <= 10 ? .red : .primary)
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < game.lives ? "heart.fill" : "heart")
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                Spacer(minLength: 0)
                Button { game.pause() } label: {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 18, weight: .bold))
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                Image(systemName: game.chestVisible ? "shippingbox.fill" : "sparkles")
                Text(game.chestVisible ? "Идите к сундуку!" : "Собрано \(game.collected) из \(game.goal)")
                    .font(.footnote.weight(.semibold))
                ProgressView(value: Double(game.collected), total: Double(max(game.goal, 1)))
                    .tint(game.chestVisible ? .green : .cyan)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private func pill(_ icon: String, _ text: String, color: Color = .primary) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(text).monospacedDigit()
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(color)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }

    // MARK: Карточки экранов

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) { content() }
                .padding(24)
                .frame(maxWidth: 360)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
                .padding(24)
        }
    }

    private func title(_ text: String, icon: String, color: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 48)).foregroundStyle(color)
            Text(text).font(.title.weight(.heavy)).multilineTextAlignment(.center)
        }
    }

    private func stat(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
        }
    }

    private func primary(_ text: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func secondary(_ text: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
