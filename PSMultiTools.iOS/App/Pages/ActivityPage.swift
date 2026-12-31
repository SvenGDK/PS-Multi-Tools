import SwiftUI

/// Running and finished jobs.
struct ActivityPage: View {
    var body: some View {
        let center = AppHost.shared.jobs
        PageFrame(t("Activity"), isMain: true) {
            if center.jobs.isEmpty {
                EmptyState(.activity, t("Nothing here yet"), t("Start a download or a tool, and its progress shows up here."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) { ForEach(center.jobs) { JobCard(job: $0) } }.padding(EdgeInsets(top: 4, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge)).frame(maxWidth: 760).frame(maxWidth: .infinity)
                }
            }
        } actions: {
            if center.jobs.contains(where: { !$0.isActive }) { BarAction(.trash, t("Clear finished")) { center.clearFinished() } }
        }
    }
}

private struct JobCard: View {
    let job: Job

    var body: some View {
        let isWaiting = job.isActive && !job.isStopping
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Button { AppHost.shared.openJob(job) } label: {
                    HStack(spacing: 14) {
                        icon
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Texts.inOrder(job.title)).font(.headline).foregroundStyle(palette.fg).lineLimit(2)
                            let text = job.isActive ? job.status : job.result?.message ?? ""
                            if !text.isEmpty && text != job.title { Hint(text, maxLines: 3) }
                            if isWaiting && !job.amount.isEmpty { Hint(job.amount).monospacedDigit() }
                            if !job.isActive { Hint(Dates.dateTime(job.started)) }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if isWaiting { IconAction(.x, t("Cancel")) { AppHost.shared.jobs.cancel(job) } }
            }
            if job.isActive { JobBar(fraction: job.progress.fraction) }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: isWaiting ? 6 : 16))
        .cardFrame()
    }

    @ViewBuilder
    private var icon: some View {
        switch job.state {
        case .running: IconView(job.icon).foregroundStyle(palette.accentText)
        // A result can have a warning, for example when some files are missing. Its text tells the reason.
        case .done: IconView((job.result?.state ?? .good).icon).foregroundStyle((job.result?.state ?? .good).color).accessibilityHidden(false).accessibilityLabel(t("Finished"))
        case .failed: IconView(ResultState.bad.icon).foregroundStyle(palette.bad).accessibilityHidden(false).accessibilityLabel(t("Failed"))
        case .cancelled: IconView(.circleX).foregroundStyle(palette.fgMuted).accessibilityHidden(false).accessibilityLabel(t("Canceled"))
        }
    }
}
