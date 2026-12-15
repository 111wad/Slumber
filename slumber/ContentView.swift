import SwiftUI

struct ContentView: View {
    @State private var manager = GamepadManager()

    var body: some View {
        VStack(spacing: 20) {
            headerSection

            Divider()

            HStack(spacing: 28) {
                dpadView
                sticksSection
                faceButtonsView
            }

            shouldersAndTriggersSection

            systemButtonsSection

            Divider()

            eventLogSection
        }
        .padding(24)
        .frame(minWidth: 720, minHeight: 540)
    }

    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Slumber — Radar de mandos")
                    .font(.title2.bold())
                if manager.connectedControllers.isEmpty {
                    Text("Ningún mando conectado. Enciende tu mando en modo Bluetooth.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(manager.connectedControllers) { controller in
                        Text("Conectado: \(controller.name) (\(controller.category))")
                            .foregroundStyle(.green)
                            .fontWeight(.medium)
                    }
                }
            }

            Spacer()

            Label("Segundo plano activo", systemImage: "antenna.radiowaves.left.and.right")
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary, in: Capsule())
        }
    }

    private var dpadView: some View {
        VStack(spacing: 6) {
            Text("Cruceta").font(.caption).foregroundStyle(.secondary)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("↑", active: manager.state.dpadUp)
                    Color.clear.frame(width: 44, height: 44)
                }
                GridRow {
                    buttonBadge("←", active: manager.state.dpadLeft)
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("→", active: manager.state.dpadRight)
                }
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("↓", active: manager.state.dpadDown)
                    Color.clear.frame(width: 44, height: 44)
                }
            }
        }
    }

    private var faceButtonsView: some View {
        VStack(spacing: 6) {
            Text("Botones").font(.caption).foregroundStyle(.secondary)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("Y", active: manager.state.buttonY)
                    Color.clear.frame(width: 44, height: 44)
                }
                GridRow {
                    buttonBadge("X", active: manager.state.buttonX)
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("B", active: manager.state.buttonB)
                }
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("A", active: manager.state.buttonA)
                    Color.clear.frame(width: 44, height: 44)
                }
            }
        }
    }

    private var sticksSection: some View {
        HStack(spacing: 20) {
            stickPad(
                title: "Stick Izq",
                x: manager.state.leftX,
                y: manager.state.leftY,
                clicked: manager.state.leftStickClick
            )
            stickPad(
                title: "Stick Der",
                x: manager.state.rightX,
                y: manager.state.rightY,
                clicked: manager.state.rightStickClick
            )
        }
    }

    private var shouldersAndTriggersSection: some View {
        HStack(spacing: 16) {
            buttonBadge("L1", active: manager.state.leftShoulder, width: 64)
            triggerBar(title: "L2", value: manager.state.leftTrigger)
            Spacer()
            triggerBar(title: "R2", value: manager.state.rightTrigger)
            buttonBadge("R1", active: manager.state.rightShoulder, width: 64)
        }
    }

    private var systemButtonsSection: some View {
        HStack(spacing: 12) {
            buttonBadge("Opciones", active: manager.state.buttonOptions, width: 90)
            buttonBadge("Home", active: manager.state.buttonHome, width: 80)
            buttonBadge("Menú", active: manager.state.buttonMenu, width: 80)
        }
    }

    private var eventLogSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Últimas pulsaciones")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            if manager.eventLog.isEmpty {
                Text("Pulsa cualquier botón del mando para ver eventos aquí…")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(Array(manager.eventLog.prefix(5).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.callout, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func buttonBadge(_ label: String, active: Bool, width: CGFloat = 44) -> some View {
        Text(label)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: width, height: 44)
            .background(active ? Color.accentColor : Color.secondary.opacity(0.18))
            .foregroundStyle(active ? .white : .primary)
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func triggerBar(title: String, value: Float) -> some View {
        VStack(spacing: 4) {
            Text("\(title): \(Int(value * 100))%")
                .font(.caption2)
                .foregroundStyle(.secondary)
            ProgressView(value: Double(value), total: 1.0)
                .frame(width: 110)
        }
    }

    private func stickPad(title: String, x: Float, y: Float, clicked: Bool) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ZStack {
                Circle()
                    .stroke(clicked ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: clicked ? 3 : 1.5)
                    .frame(width: 90, height: 90)
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 16, height: 16)
                    .offset(x: CGFloat(x) * 34, y: CGFloat(-y) * 34)
            }
            Text(String(format: "X: %.2f  Y: %.2f", x, y))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
    }
}

#Preview {
    ContentView()
}
