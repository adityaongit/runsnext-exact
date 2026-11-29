import RunsnextClient
import RunsnextCore
import SwiftUI

/// The leading status glyph. An in-progress run spins while `animated` is true and shows a
/// still glyph otherwise, so nothing animates where nobody can see it.
public struct StatusGlyph: View {
    let status: RowStatus
    let animated: Bool

    public init(status: RowStatus, animated: Bool) {
        self.status = status
        self.animated = animated
    }

    public var body: some View {
        Group {
            if status.isInProgress && animated {
                ProgressView()
                    .controlSize(.small)
                    .tint(Palette.textMuted)
                    .scaleEffect(0.72)
                    .frame(width: 13, height: 13)
            } else {
                Image(systemName: status.symbol)
                    .font(RunType.glyph)
                    .foregroundStyle(status.color)
            }
        }
        .frame(minWidth: RunMetrics.statusColumn)
        .accessibilityLabel(status.label)
    }
}

/// A pull request's number on a soft accent capsule.
public struct PullRequestTag: View {
    let number: Int?

    public init(number: Int?) { self.number = number }

    public var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.triangle.pull").font(RunType.smallGlyph)
            Text(number.map { "#" + String($0) } ?? "PR").font(RunType.tag).monospacedDigit()
        }
        .foregroundStyle(Palette.accent)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(Capsule().fill(Palette.accentSoft))
        .fixedSize()
    }
}

/// Where a branch is deployed, in the environment's color. Pulses while a deploy is running.
public struct EnvironmentBadge: View {
    let environment: DeployEnvironment
    let isDeploying: Bool
    let animated: Bool

    public init(_ environment: DeployEnvironment, isDeploying: Bool = false, animated: Bool = true) {
        self.environment = environment
        self.isDeploying = isDeploying
        self.animated = animated
    }

    public var body: some View {
        HStack(spacing: 3) {
            Image(systemName: environment.badgeIcon)
                .font(RunType.smallGlyph)
                .symbolEffect(.pulse, options: .repeating, isActive: isDeploying && animated)
            Text(environment.label).font(RunType.tagStrong)
        }
        .foregroundStyle(environment.tint)
        .opacity(isDeploying ? 0.7 : 1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDeploying ? "Deploying to \(environment.label)" : "On \(environment.label)")
    }
}

/// Auto-approve is armed for the run.
public struct AutoTag: View {
    public init() {}
    public var body: some View {
        Text("Auto").font(RunType.tag).foregroundStyle(Palette.accent).fixedSize()
    }
}

/// Auto-approve is armed for an approval waiting in Pending approvals.
public struct ArmedTag: View {
    public init() {}
    public var body: some View {
        Text("Armed")
            .font(RunType.tagStrong)
            .foregroundStyle(Palette.accent)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(Palette.accentSoft))
            .fixedSize()
    }
}

/// A held deploy whose branch has a newer build, so deploying it ships older code.
public struct SupersededTag: View {
    public init() {}
    public var body: some View {
        Text(RunCopy.superseded).font(RunType.tagStrong).foregroundStyle(Palette.warning).fixedSize()
    }
}

/// One Vercel deployment: a triangle in the deployment's status color.
public struct VercelMark: View {
    let status: RowStatus
    let animated: Bool

    public init(status: RowStatus, animated: Bool) {
        self.status = status
        self.animated = animated
    }

    public var body: some View {
        Image(systemName: "triangle.fill")
            .font(RunType.smallGlyph)
            .foregroundStyle(status.vercelColor)
            .symbolEffect(.pulse, options: .repeating, isActive: status.isInProgress && animated)
    }
}

/// How many approvals are waiting, in the warning color.
public struct CountBadge: View {
    let count: Int

    public init(_ count: Int) { self.count = count }

    public var body: some View {
        Text(String(count))
            .font(RunType.tag)
            .monospacedDigit()
            .foregroundStyle(Palette.warning)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.warning.opacity(0.10)))
            .fixedSize()
            .accessibilityLabel("\(count) waiting")
    }
}
