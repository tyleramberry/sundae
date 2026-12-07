import SundaeCore
import SwiftUI

/// Seven-day grid: the user's real Google Calendar events underneath, and
/// Sundae's proposed (solid) or draft (dashed) blocks on top.
struct WeekCalendarView: View {
    let events: [CalendarEvent]
    let blocks: [GridBlock]
    let weekStart: Date
    let colorIndex: (String) -> Int

    private let startHour = 6
    private let endHour = 23
    private let hourHeight: CGFloat = 44
    private let gutter: CGFloat = 48
    private let calendar = Calendar.current

    private var days: [Date] {
        let start = calendar.startOfDay(for: weekStart)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            allDayStrip
            Divider()
            ScrollView(.vertical) {
                GeometryReader { geo in
                    let columnWidth = (geo.size.width - gutter) / 7
                    ZStack(alignment: .topLeading) {
                        hourLines
                        ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                            dayColumn(day)
                                .frame(width: columnWidth, height: totalHeight)
                                .offset(x: gutter + CGFloat(index) * columnWidth)
                        }
                        nowLine(columnWidth: columnWidth)
                    }
                }
                .frame(height: totalHeight)
                .padding(.top, 8)
            }
            .defaultScrollAnchor(UnitPoint(x: 0, y: CGFloat(8 - startHour) / CGFloat(endHour - startHour)))
        }
        .background(.white)
    }

    private var totalHeight: CGFloat { CGFloat(endHour - startHour) * hourHeight }

    private var header: some View {
        HStack(spacing: 0) {
            Spacer().frame(width: gutter, height: 1)
            ForEach(days, id: \.self) { day in
                let isToday = calendar.isDateInToday(day)
                VStack(spacing: 1) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                    Text(day.formatted(.dateTime.day()))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isToday ? .white : Theme.ink)
                        .frame(width: 26, height: 26)
                        .background(isToday ? Theme.strawberry : .clear, in: Circle())
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var allDayStrip: some View {
        let allDay = events.filter(\.isAllDay)
        if !allDay.isEmpty {
            HStack(alignment: .top, spacing: 0) {
                Text("all-day")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.inkMuted)
                    .frame(width: gutter)
                ForEach(days, id: \.self) { day in
                    VStack(spacing: 2) {
                        ForEach(allDay.filter { covers($0, day) }, id: \.identifier) { event in
                            Text(event.summary ?? "Busy")
                                .font(.system(size: 10))
                                .lineLimit(1)
                                .padding(.horizontal, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func covers(_ event: CalendarEvent, _ day: Date) -> Bool {
        guard let start = event.startDate, let end = event.endDate else { return false }
        return start <= day && day < end
    }

    private var hourLines: some View {
        ForEach(startHour..<endHour, id: \.self) { hour in
            let y = CGFloat(hour - startHour) * hourHeight
            HStack(alignment: .top, spacing: 4) {
                Text(hourLabel(hour))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.inkMuted)
                    .frame(width: gutter - 6, alignment: .trailing)
                    .offset(y: -6)
                Rectangle().fill(Theme.surface).frame(height: 1)
            }
            .offset(y: y)
        }
    }

    private func hourLabel(_ hour: Int) -> String {
        let suffix = hour < 12 ? "am" : "pm"
        let h = hour % 12 == 0 ? 12 : hour % 12
        return "\(h)\(suffix)"
    }

    private func dayColumn(_ day: Date) -> some View {
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: day)!
        let dayEvents = events.filter { !$0.isAllDay && ($0.startDate.map { $0 >= day && $0 < dayEnd } ?? false) }
        let dayBlocks = blocks.filter { $0.start >= day && $0.start < dayEnd }
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Theme.surface).frame(width: 1).frame(maxHeight: .infinity)
                ForEach(dayEvents, id: \.identifier) { event in
                    if let start = event.startDate, let end = event.endDate {
                        eventView(title: event.summary ?? "Busy", start: start, end: end)
                            .frame(width: geo.size.width - 6, height: height(start, end))
                            .offset(x: 3, y: offset(start))
                    }
                }
                ForEach(dayBlocks) { block in
                    blockView(block)
                        .frame(width: geo.size.width * 0.78, height: height(block.start, block.end))
                        .offset(x: geo.size.width * 0.2, y: offset(block.start))
                }
            }
        }
    }

    private func offset(_ date: Date) -> CGFloat {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hours = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60 - Double(startHour)
        return CGFloat(min(max(hours, 0), Double(endHour - startHour))) * hourHeight
    }

    private func height(_ start: Date, _ end: Date) -> CGFloat {
        let minutes = max(end.timeIntervalSince(start) / 60, 20)
        return max(CGFloat(minutes / 60) * hourHeight - 2, 16)
    }

    private func eventView(title: String, start: Date, end: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
            Text(start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 9))
                .foregroundStyle(Theme.inkSecondary)
        }
        .foregroundStyle(Theme.ink.opacity(0.75))
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.border))
        .clipped()
    }

    private func blockView(_ block: GridBlock) -> some View {
        let color = Theme.flavor(colorIndex(block.role))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                if block.conflictsWith != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 8))
                }
                Text(block.description)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(2)
            }
            Text(block.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 9))
                .opacity(0.85)
        }
        .foregroundStyle(block.isDraft ? color : .white)
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(block.isDraft ? color.opacity(0.12) : color.opacity(0.92), in: RoundedRectangle(cornerRadius: 5))
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(
                    block.conflictsWith != nil ? Theme.warning : color,
                    style: StrokeStyle(lineWidth: block.conflictsWith != nil ? 2 : 1, dash: block.isDraft ? [4, 3] : [])
                )
        )
        .clipped()
        .help(block.conflictsWith.map { "\(block.role) · \(block.description) — overlaps \($0)" } ?? "\(block.role) · \(block.description)")
    }

    @ViewBuilder
    private func nowLine(columnWidth: CGFloat) -> some View {
        let now = Date()
        if let index = days.firstIndex(where: { calendar.isDate($0, inSameDayAs: now) }) {
            let hour = calendar.component(.hour, from: now)
            if hour >= startHour && hour < endHour {
                Rectangle()
                    .fill(Theme.strawberry)
                    .frame(width: columnWidth, height: 2)
                    .offset(x: gutter + CGFloat(index) * columnWidth, y: offset(now))
            }
        }
    }
}
