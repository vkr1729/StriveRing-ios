import SwiftUI

struct TrendsView: View {
    @Environment(SessionStore.self) private var store

    private var calendar: Calendar { Calendar.current }

    /// Everything the report shows, computed once per render.
    private struct WeekStats {
        let focusHours: Double
        let driftHours: Double
        let workoutDays: Int
        let focusGatePassed: Int
        let focusGateTotal: Int
    }

    private func weekStats(now: Date) -> WeekStats {
        let week = AlignmentEngine.weekInterval(containing: now, calendar: calendar)
        // The report covers the current Monday–Sunday week; a day of slack
        // keeps the overnight sleep that ends on Monday morning.
        let sessions = store.sessions(
            startingOnOrAfter: calendar.date(byAdding: .day, value: -1, to: week.start) ?? .distantPast
        )
        let weekSessions = sessions.filter { $0.startTime >= week.start && $0.startTime < week.end }
        func hours(_ kind: PillarKind) -> Double {
            weekSessions.filter { $0.category == kind }.reduce(0) { $0 + $1.durationSeconds } / 3600.0
        }

        // Weekdays (Mon–Fri) of this week up to and including today.
        var passed = 0
        var total = 0
        var day = week.start
        while day <= now && day < week.end {
            if !calendar.isDateInWeekend(day) {
                total += 1
                if AlignmentEngine.calculate(sessions: sessions, for: day, now: now, calendar: calendar).focusGatePassed {
                    passed += 1
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        return WeekStats(
            focusHours: hours(.focusWork),
            driftHours: hours(.drift),
            workoutDays: AlignmentEngine.qualifyingWorkoutDays(in: sessions, weekOf: now, calendar: calendar),
            focusGatePassed: passed,
            focusGateTotal: max(1, total)
        )
    }

    var body: some View {
        let stats = weekStats(now: .now)
        let totalFocusHours = stats.focusHours
        let totalDriftHours = stats.driftHours
        let uniqueWorkoutDays = stats.workoutDays

        // RootView already wraps this tab in a NavigationStack; a second one
        // nested inside it breaks pushes to Calibration.
        ZStack {
            Color.srCanvas.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Header
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Weekly Report")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.srMutedInk)
                        Text("Accountability")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(Color.srInk)
                    }
                    .padding(.top, 4)

                    // 3-Pack Metric Summary
                    HStack(spacing: 8) {
                        MetricBox(
                            value: String(format: "%.1fh", totalFocusHours),
                            label: "Focus Locked",
                            color: .srFocus
                        )

                        MetricBox(
                            value: "\(uniqueWorkoutDays) of 6",
                            label: "Workouts ✓",
                            color: .srWorkout
                        )

                        MetricBox(
                            value: totalDriftHours > 0 ? String(format: "-%.1fh", totalDriftHours) : "0h",
                            label: "Drift Leak",
                            color: .srDrift
                        )
                    }

                    // Workout Habit Turnaround Card (5-6x / week)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Workout Target: 5–6 / Week")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Color.srWorkout)
                                Text("Rebuilding frequency: 40m sessions count in full")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.srMutedInk)
                            }
                            Spacer()
                            let pct = Int((Double(uniqueWorkoutDays) / 6.0) * 100)
                            Text("\(pct)%")
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .foregroundStyle(Color.srWorkout)
                                .monospacedDigit()
                        }

                        // 6-segment habit tracker
                        HStack(spacing: 6) {
                            ForEach(0..<6, id: \.self) { index in
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(index < uniqueWorkoutDays ? Color.srWorkout : Color.srSurfaceMuted)
                                    .frame(height: 8)
                            }
                        }
                    }
                    .clearGlass(radius: 18, padding: 14)

                    // Focus Compliance Card (≥6h Gate)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Focus Gate Compliance (≥6h)")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.srInk)
                            Spacer()
                            Text("\(stats.focusGatePassed)/\(stats.focusGateTotal) Weekdays")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color.srFocus)
                        }

                        Text("Locking in 6.0 hours ensures no weekday slacking. Weekly total: \(String(format: "%.1fh", totalFocusHours)) deep output.")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.srMutedInk)
                    }
                    .clearGlass(radius: 18, padding: 14)

                    // Drift Audit Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.srDrift)
                            Text("Weekly Drift Audit")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.srDrift)
                            Spacer()
                            Text(totalDriftHours > 0 ? String(format: "-%.1fh", totalDriftHours) : "Clean Week")
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(Color.srDrift)
                        }

                        if totalDriftHours > 0 {
                            Text("You lost \(String(format: "%.1f", totalDriftHours)) hours to social media/video rabbit holes. Reclaiming this time adds \(String(format: "%.0f", totalDriftHours * 60)) minutes of sacred presence with your son.")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.srInk.opacity(0.8))
                        } else {
                            Text("Zero mindless drift logged this week. Full presence preserved!")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.srBrand)
                        }
                    }
                    .padding(14)
                    .background(Color.srDriftSoft)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.srDrift.opacity(0.25), lineWidth: 1)
                    )

                    // Navigation to Calibration & Settings
                    NavigationLink(destination: CalibrationView()) {
                        HStack {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 14))
                            Text("Target Calibration & Settings")
                                .font(.system(size: 13, weight: .bold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.srMutedInk)
                        }
                        .foregroundStyle(Color.srInk)
                        .padding(14)
                        .background(Color.srSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.srLine, lineWidth: 1))
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 100)
                }
                .padding(.horizontal, 18)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MetricBox: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundStyle(color)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.srMutedInk)
                .textCase(.uppercase)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .clearGlass(radius: 14, padding: 0)
    }
}
