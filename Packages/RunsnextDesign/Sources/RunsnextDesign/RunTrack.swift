import RunsnextClient
import RunsnextCore
import SwiftUI

/// A run drawn as its pipeline. Jobs in a row with the same status share one segment, sized by
/// how many jobs it holds, and the run's status glyph sits at the job the run has reached: the
/// failed job, the approval gate, the running job, or the end of a finished run. A run with no
/// job list (a Vercel deployment, or a cache written before jobs were sent) is one segment.
public struct RunTrackModel: Equatable {
    /// Consecutive jobs with one status.
    public struct Span: Equatable {
        public let status: RowStatus
        public let count: Int

        public init(status: RowStatus, count: Int) {
            self.status = status
            self.count = count
        }
    }

    /// The run's own status, drawn as the glyph.
    public let status: RowStatus
    /// The jobs before and after the glyph, in workflow order.
    public let before: [Span]
    public let after: [Span]
    /// How many jobs the run has, or 0 when the run sent none.
    public let jobCount: Int
    /// Which job the glyph stands on, counting from 0.
    public let headIndex: Int

    public init(status: RowStatus, jobs: [RowStatus] = []) {
        self.status = status
        guard jobs.count > 1 else {
            // One segment in the run's color: the glyph ends a finished run and starts one still
            // going, so the bar reads as done or as still ahead.
            let bar = [Span(status: status, count: 1)]
            let finished = !status.isInProgress && status != .onHold
            self.before = finished ? bar : []
            self.after = finished ? [] : bar
            self.jobCount = jobs.count
            self.headIndex = 0
            return
        }
        let head = Self.headIndex(status: status, jobs: jobs)
        self.before = Self.spans(jobs[..<head])
        self.after = Self.spans(jobs[(head + 1)...])
        self.jobCount = jobs.count
        self.headIndex = head
    }

    public init(build: BuildSummary) {
        self.init(status: RowStatus(build.normalizedStatus),
                  jobs: (build.jobs ?? []).map { RowStatus(status: $0.status) })
    }

    /// "Job 3 of 5, Needs approval", or the status alone for a run without jobs.
    public var summary: String {
        guard jobCount > 1 else { return status.label }
        return "Job \(headIndex + 1) of \(jobCount), \(status.label)"
    }

    static func headIndex(status: RowStatus, jobs: [RowStatus]) -> Int {
        let last = jobs.count - 1
        func first(_ match: (RowStatus) -> Bool) -> Int? { jobs.firstIndex(where: match) }
        switch status {
        case .failed:
            return first { $0 == .failed } ?? last
        case .onHold:
            return first { $0 == .onHold } ?? first { $0 != .success } ?? last
        case .running, .queued:
            return first { $0 == .running } ?? first { $0 != .success } ?? last
        case .canceled:
            return first { $0 == .canceled } ?? last
        case .success, .neutral:
            return last
        }
    }

    static func spans(_ jobs: ArraySlice<RowStatus>) -> [Span] {
        var spans: [Span] = []
        for job in jobs {
            if let previous = spans.last, previous.status == job {
                spans[spans.count - 1] = Span(status: job, count: previous.count + 1)
            } else {
                spans.append(Span(status: job, count: 1))
            }
        }
        return spans
    }
}

/// The track at a fixed width, so the tracks of a list form one column.
public struct RunTrack: View {
    let model: RunTrackModel
    let animated: Bool

    /// `animated` spins the glyph of a run in progress; pass false where nobody can see it.
    public init(_ model: RunTrackModel, animated: Bool) {
        self.model = model
        self.animated = animated
    }

    public init(build: BuildSummary, animated: Bool) {
        self.init(RunTrackModel(build: build), animated: animated)
    }

    public init(status: RowStatus, animated: Bool) {
        self.init(RunTrackModel(status: status), animated: animated)
    }

    public var body: some View {
        let pieces = model.before.count + model.after.count
        let widths = Self.widths(for: model.before + model.after, pieces: pieces)
        HStack(alignment: .center, spacing: RunMetrics.trackGap) {
            ForEach(Array(model.before.enumerated()), id: \.offset) { index, span in
                segment(span, width: widths[index])
            }
            StatusGlyph(status: model.status, animated: animated)
                .frame(width: RunMetrics.statusColumn)
            ForEach(Array(model.after.enumerated()), id: \.offset) { index, span in
                segment(span, width: widths[model.before.count + index])
            }
        }
        .frame(width: RunMetrics.trackWidth, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.summary)
    }

    private func segment(_ span: RunTrackModel.Span, width: CGFloat) -> some View {
        Capsule(style: .continuous)
            .fill(Self.fill(span.status))
            .frame(width: width, height: RunMetrics.trackHeight)
    }

    /// Each segment gets the minimum width, then a share of what is left by how many jobs it holds.
    static func widths(for spans: [RunTrackModel.Span], pieces: Int) -> [CGFloat] {
        guard pieces > 0 else { return [] }
        let available = RunMetrics.trackWidth - RunMetrics.statusColumn - RunMetrics.trackGap * CGFloat(pieces)
        let minimum: CGFloat = 2
        let jobs = CGFloat(spans.reduce(0) { $0 + $1.count })
        let spare = available - minimum * CGFloat(pieces)
        guard spare > 0, jobs > 0 else { return spans.map { _ in max(1, available / CGFloat(pieces)) } }
        return spans.map { minimum + spare * CGFloat($0.count) / jobs }
    }

    /// A job's own color. Jobs that have not started sit on the rail.
    static func fill(_ status: RowStatus) -> Color {
        switch status {
        case .success: return Palette.success
        case .failed: return Palette.danger
        case .onHold: return Palette.warning
        case .running: return Palette.accent
        case .canceled: return Palette.textMuted
        case .queued, .neutral: return Palette.rail
        }
    }
}

/// How the watched branches stand, counted for the status line at the top of the menu and of
/// Projects.
public struct RunTally: Equatable {
    public var needsYou = 0
    public var running = 0
    public var failing = 0
    public var passing = 0

    public init(needsYou: Int = 0, running: Int = 0, failing: Int = 0, passing: Int = 0) {
        self.needsYou = needsYou
        self.running = running
        self.failing = failing
        self.passing = passing
    }

    /// Approvals are counted once, from the approvals list; a branch waiting at a gate is not
    /// counted again as running.
    public init(cards: [MergedRepoCardModel], approvals: Int) {
        needsYou = approvals
        for row in cards.flatMap(\.branches) {
            let status = row.aggregateStatus
            if status.isRunning { running += 1 }
            else if status.isFailure { failing += 1 }
            else if status.isSuccess { passing += 1 }
        }
    }

    public var isEmpty: Bool { needsYou + running + failing + passing == 0 }

    /// "1 needs you, 1 running, 5 passing"
    public var spoken: String {
        parts.map { "\($0.count) \($0.word)" }.joined(separator: ", ")
    }

    var parts: [(count: Int, word: String, color: Color)] {
        [(needsYou, "needs you", Palette.warning), (running, "running", Palette.accent),
         (failing, "failing", Palette.danger), (passing, "passing", Palette.success)]
            .filter { $0.0 > 0 }
            .map { (count: $0.0, word: $0.1, color: $0.2) }
    }
}

/// "1 needs you · 1 running · 5 passing": each count in its status color, the words in text color.
public struct RunTallyLine: View {
    let tally: RunTally

    public init(_ tally: RunTally) { self.tally = tally }

    public var body: some View {
        Group {
            if tally.isEmpty {
                Text(RunCopy.noRunsYet).foregroundStyle(Palette.textMuted)
            } else {
                tally.parts.enumerated().reduce(Text(verbatim: "")) { line, item in
                    let (index, part) = item
                    let separator = Text(verbatim: index == 0 ? "" : " · ").foregroundStyle(Palette.textMuted)
                    let count = Text(verbatim: String(part.count)).foregroundStyle(part.color).monospacedDigit()
                    let word = Text(verbatim: " " + part.word).foregroundStyle(Palette.text)
                    return Text("\(line)\(separator)\(count)\(word)")
                }
            }
        }
        .font(RunType.tally)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tally.isEmpty ? RunCopy.noRunsYet : tally.spoken)
        .accessibilityAddTraits(.isHeader)
    }
}
