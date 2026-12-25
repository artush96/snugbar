import SnugbarCore
import SwiftUI

/// Every use of the microphone and the camera, by day.
struct WatchHistoryView: View {
    let watch: DeviceWatch
    @State private var device: WatchedDevice?
    @State private var isClearing = false

    struct Day: Identifiable, Equatable {
        let id: Date
        var uses: [DeviceUse]
    }

    /// Newest first, as the list already is.
    static func days(
        _ uses: [DeviceUse], of device: WatchedDevice?, calendar: Calendar = .current
    ) -> [Day] {
        var days: [Day] = []
        for use in uses where device == nil || use.user.device == device {
            let start = calendar.startOfDay(for: use.start)
            if days.last?.id == start {
                days[days.count - 1].uses.append(use)
            } else {
                days.append(Day(id: start, uses: [use]))
            }
        }
        return days
    }

    var body: some View {
        let days = Self.days(watch.log.uses, of: device)
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            Text(Strings.watchHistory).font(Theme.Typeface.heading).accessibilityAddTraits(.isHeader)
            Segments(title: Strings.watchHistory, values: [nil, .mic, .camera], selection: $device) {
                device in
                Text(device.map(Strings.title) ?? Strings.all)
            }
            if days.isEmpty {
                Text(Strings.watchEmpty)
                    .foregroundStyle(Theme.Palette.onWindowMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.Space.medium) {
                        ForEach(days) { day in
                            Text(day.id.formatted(date: .complete, time: .omitted))
                                .font(Theme.Typeface.caption)
                                .foregroundStyle(Theme.Palette.onWindowMuted)
                                .accessibilityAddTraits(.isHeader)
                            VStack(spacing: Theme.Space.medium) {
                                ForEach(day.uses) { row($0) }
                            }
                            .padding(Theme.Space.medium)
                            .background(
                                Theme.Palette.control,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                        }
                    }
                }
            }
            HStack {
                Text(Strings.watchCount(watch.log.uses.count)).foregroundStyle(Theme.Palette.onWindowMuted)
                Spacer()
                Button(Strings.watchClear + "…") { isClearing = true }.disabled(watch.log.uses.isEmpty)
            }
        }
        .font(Theme.Typeface.row)
        .padding(Theme.Space.large)
        .padding(.top, Theme.Space.large)
        .alert(Strings.watchClearAsk, isPresented: $isClearing) {
            Button(Strings.delete, role: .destructive) { watch.clear() }
            Button(Strings.cancel, role: .cancel) {}
        }
    }

    private func row(_ use: DeviceUse) -> some View {
        let isRunning = watch.log.running.contains(use.id)
        return HStack(spacing: Theme.Space.medium) {
            Image(systemName: use.user.device.symbol)
                .frame(width: Theme.Size.smallIcon)
                .accessibilityLabel(Strings.title(of: use.user.device))
            VStack(alignment: .leading, spacing: 2) {
                Text(Strings.name(of: use.user))
                Text(Strings.times(of: use, isRunning: isRunning))
                    .foregroundStyle(Theme.Palette.onWindowMuted)
            }
            Spacer(minLength: Theme.Space.medium)
            Text(Strings.length(of: use, isRunning: isRunning))
                .foregroundStyle(isRunning ? Theme.Palette.granted : Theme.Palette.onWindowMuted)
        }
        .accessibilityElement(children: .combine)
    }
}
