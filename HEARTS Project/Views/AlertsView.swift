import SwiftUI

// Alerts tab: warnings happening right now + notifications HEARTS already sent.
struct AlertsView: View {
    let store: PatientStore
    let actions: HeaderActions

    @AppStorage("notificationsOn") private var notificationsOn = false
    @State private var log: [AlertLogEntry] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ScreenHeader(title: "Alerts",
                             subtitle: store.activeAlerts.isEmpty ? "Nothing to worry about" : "\(store.activeAlerts.count) right now",
                             patientName: store.twin?.patient.name,
                             actions: actions)

                if !notificationsOn {
                    Button(action: actions.openSettings) {
                        DarkCard(title: "Turn on notifications", showsArrow: true) {
                            Text("Get a notification when the air is bad, it's very hot or cold, or the weather service sends an alert for your area.")
                                .font(.hearts(.title3))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .buttonStyle(.plain)
                }

                DarkCard(title: "Right Now") {
                    if store.activeAlerts.isEmpty {
                        HStack(spacing: 14) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(.green)
                            Text("No warnings for your area right now.")
                                .font(.hearts(.title3))
                        }
                    }
                    ForEach(store.activeAlerts.indices, id: \.self) { index in
                        let alert = store.activeAlerts[index]
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: alert.icon)
                                .font(.hearts(.title))
                                .foregroundStyle(color(alert.color))
                                .frame(width: 40)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(alert.title)
                                    .font(.hearts(.title3, .bold))
                                Text(alert.detail)
                                    .font(.hearts(.body))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if !log.isEmpty {
                    DarkCard(title: "Earlier") {
                        ForEach(log) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(entry.title)
                                        .font(.hearts(.headline))
                                    Spacer()
                                    Text(entry.date.formatted(.relative(presentation: .named)))
                                        .font(.hearts(.subheadline))
                                        .foregroundStyle(.secondary)
                                }
                                Text(entry.body)
                                    .font(.hearts(.body))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 30)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await store.refresh(force: true)
            log = AlertLog.load()
        }
        .onAppear { log = AlertLog.load() }
    }

    private func color(_ name: String) -> Color {
        switch name {
        case "red": return .red
        case "orange": return .orange
        case "blue": return .cyan
        default: return .yellow
        }
    }
}
