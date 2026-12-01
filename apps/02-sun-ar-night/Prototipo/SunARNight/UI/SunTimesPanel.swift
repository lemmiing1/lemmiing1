import SwiftUI

/// Panel con las horas clave del día (hora local del dispositivo).
struct SunTimesPanel: View {
    let day: SolarDay
    let current: SolarPosition?
    var isFallbackLocation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isFallbackLocation {
                Text("Sin GPS: usando Madrid").font(.caption2).foregroundStyle(.yellow)
            }
            if let current {
                Text(String(format: "Sol (hora elegida) · az %.1f° · elev %.1f°", current.azimuth, current.elevation))
                    .font(.headline)
            }
            if day.isPolarDay { Text("Sol de medianoche: no se pone").font(.caption) }
            if day.isPolarNight { Text("Noche polar: no sale").font(.caption) }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                row("Blue hour mañana", day.blueHourMorning, color: .blue)
                row("Golden hour mañana", day.goldenHourMorning, color: .orange)
                row("Amanecer", day.sunrise)
                row("Mediodía solar", day.solarNoon, extra: String(format: "%.0f°", day.noonElevation))
                row("Golden hour tarde", day.goldenHourEvening, color: .orange)
                row("Ocaso", day.sunset)
                row("Blue hour tarde", day.blueHourEvening, color: .blue)
                row("Fin crepúsculo civil", day.civilDusk)
                row("Fin crepúsculo náutico", day.nauticalDusk)
            }
            .font(.caption.monospacedDigit())
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func format(_ d: Date?) -> String {
        guard let d else { return "—" }
        let f = DateFormatter()
        f.timeZone = day.timeZone
        f.dateFormat = "HH:mm"
        return f.string(from: d)
    }

    @ViewBuilder
    private func row(_ title: String, _ date: Date?, extra: String? = nil) -> some View {
        GridRow {
            Text(title)
            Text(format(date) + (extra.map { " · \($0)" } ?? ""))
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ interval: DateInterval?, color: Color) -> some View {
        GridRow {
            Text(title).foregroundStyle(color)
            Text(interval.map { "\(format($0.start))–\(format($0.end))" } ?? "—")
        }
    }
}
