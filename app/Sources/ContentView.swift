import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var engine: EngineController

    var body: some View {
        ZStack {
            background

            VStack(spacing: 0) {
                header
                    .padding(.top, 40)
                    .padding(.bottom, 32)

                Spacer(minLength: 12)

                toggleCard
                    .padding(.horizontal, 28)

                Spacer(minLength: 28)
            }
        }
        .preferredColorScheme(.light)
        .onAppear {
            engine.refreshStatus()
        }
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color(red: 0.93, green: 0.94, blue: 0.92),
                Color(red: 0.88, green: 0.90, blue: 0.87),
                Color(red: 0.91, green: 0.92, blue: 0.90)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
        .overlay(
            Circle()
                .fill(Color(red: 0.55, green: 0.62, blue: 0.52).opacity(0.12))
                .frame(width: 220, height: 220)
                .blur(radius: 40)
                .offset(x: 120, y: -160)
        )
    }

    private var header: some View {
        Text("ZAPRET")
            .font(.system(size: 28, weight: .semibold, design: .rounded))
            .tracking(4)
            .foregroundStyle(Color(red: 0.22, green: 0.26, blue: 0.22))
    }

    private var toggleCard: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(engine.isRunning
                          ? Color(red: 0.42, green: 0.55, blue: 0.40).opacity(0.18)
                          : Color.black.opacity(0.04))
                    .frame(width: 128, height: 128)

                Image(systemName: engine.isRunning ? "checkmark.shield.fill" : "shield")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(engine.isRunning
                                     ? Color(red: 0.32, green: 0.48, blue: 0.34)
                                     : Color(red: 0.45, green: 0.48, blue: 0.45))
                    .symbolEffect(.bounce, value: engine.isRunning)
            }

            Button {
                Task { await engine.setEnabled(!engine.isRunning) }
            } label: {
                Text(engine.isRunning ? "Выключить" : "Включить")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: 200)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(engine.isRunning
                                  ? Color(red: 0.45, green: 0.42, blue: 0.38)
                                  : Color(red: 0.34, green: 0.48, blue: 0.36))
                    )
            }
            .buttonStyle(.plain)
            .disabled(engine.isBusy)
            .accessibilityIdentifier("powerButton")
            .accessibilityLabel(engine.isRunning ? "Выключить" : "Включить")

            Text(engine.isBusy ? "Подождите…" : (engine.isRunning ? "Включено" : "Выключено"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(red: 0.42, green: 0.45, blue: 0.42))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.72))
                .shadow(color: Color.black.opacity(0.06), radius: 18, y: 8)
        )
    }

}

struct MenuBarView: View {
    @EnvironmentObject private var engine: EngineController

    var body: some View {
        Button(engine.isRunning ? "Выключить" : "Включить") {
            Task { await engine.setEnabled(!engine.isRunning) }
        }
        .disabled(engine.isBusy)

        Divider()

        Button("Проверить Steam") {
            Task { await engine.testSteam() }
        }
        .disabled(!engine.isRunning)

        Button("Открыть окно") {
            NSApp.activate(ignoringOtherApps: true)
            if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
                window.makeKeyAndOrderFront(nil)
            } else {
                NSApp.windows.first?.makeKeyAndOrderFront(nil)
            }
        }

        Divider()

        Button("Выйти") {
            Task {
                if engine.isRunning {
                    await engine.setEnabled(false)
                }
                NSApp.terminate(nil)
            }
        }
    }
}
