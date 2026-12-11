import SwiftUI

// MARK: - 전체 성적

struct GradesOverviewView: View {
    @Environment(AppState.self) private var app
    @Binding var selection: SidebarItem?

    var body: some View {
        List {
            Section {
                ForEach(app.courses) { c in
                    Button {
                        selection = .course(c.id)
                    } label: {
                        HStack {
                            CourseDot(id: c.id, size: 10)
                            VStack(alignment: .leading) {
                                Text(c.cleanName)
                                Text(c.term?.name ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            let e = c.studentEnrollment
                            let graded = (app.assignmentsByCourse[c.id] ?? []).filter { $0.status() == .graded }.count
                            Text(L("채점 {0}건", graded)).font(.caption).foregroundStyle(.secondary)
                            if let score = e?.computedCurrentScore {
                                ProgressView(value: min(score, 100), total: 100).frame(width: 120)
                            }
                            Text(e?.computedCurrentGrade ?? Fmt.percent(e?.computedCurrentScore))
                                .font(.title3.monospacedDigit().bold())
                                .frame(width: 80, alignment: .trailing)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } footer: {
                Text(L("LMS가 계산한 현재 점수입니다. 교수자가 성적을 숨긴 과목은 표시되지 않습니다. 과목을 누르면 과제별 점수와 예상 점수 계산기를 볼 수 있습니다."))
                    .font(.caption).foregroundStyle(.secondary)
                    .formFooter()
            }
        }
        .navigationTitle(L("성적"))
    }
}

// MARK: - 과목 성적 + 예상 점수 계산기

struct GradesTab: View {
    @Environment(AppState.self) private var app
    let course: Course
    @State private var whatIf: [Int: String] = [:]

    var body: some View {
        AsyncContent(key: "grades-\(course.id)") {
            guard let client = app.client else { throw LMSError.invalidToken }
            let groups: [AssignmentGroup] = try await client.getAll(
                "/api/v1/courses/\(course.id)/assignment_groups",
                [.init(name: "include[]", value: "assignments"), .init(name: "include[]", value: "submission")])
            return groups
        } content: { groups in
            let weighted = course.applyAssignmentGroupWeights == true
            let overrides = whatIf.compactMapValues { Double($0) }
            let actual = GradeCalculator.compute(groups, weighted: weighted, overrides: [:])
            let simulated = GradeCalculator.compute(groups, weighted: weighted, overrides: overrides)
            List {
                Section {
                    HStack(spacing: 24) {
                        scoreBox(L("LMS 현재 점수"), Fmt.percent(course.studentEnrollment?.computedCurrentScore),
                                 course.studentEnrollment?.computedCurrentGrade)
                        scoreBox(L("직접 계산"), Fmt.percent(actual.total), weighted ? L("그룹 가중치 적용") : L("총점 기준"))
                        if !overrides.isEmpty {
                            scoreBox(L("예상 점수"), Fmt.percent(simulated.total), L("입력한 가정 점수 반영"))
                                .foregroundStyle(.purple)
                            Button(L("가정 점수 지우기")) { whatIf.removeAll() }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 6)
                } footer: {
                    Text(L("아직 채점되지 않은 과제에 예상 점수를 입력하면 최종 점수를 미리 계산합니다. (최저점 제외 규칙 등은 반영되지 않습니다)"))
                        .font(.caption).foregroundStyle(.secondary)
                        .formFooter()
                }

                ForEach(groups.sorted { ($0.position ?? 0) < ($1.position ?? 0) }) { g in
                    Section {
                        ForEach(g.assignments ?? []) { a in
                            gradeRow(a)
                        }
                    } header: {
                        HStack {
                            Text(g.name ?? L("그룹"))
                            if weighted, let w = g.groupWeight { Text(L("· 비중 {0}%", Fmt.score(w))) }
                            Spacer()
                            Text(Fmt.percent(simulated.groups[g.id] ?? nil))
                        }
                    }
                }
            }
        }
    }

    private func scoreBox(_ title: String, _ value: String, _ sub: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title.bold().monospacedDigit())
            if let sub { Text(sub).font(.caption2).foregroundStyle(.secondary) }
        }
    }

    private func gradeRow(_ a: Assignment) -> some View {
        let status = a.status()
        let graded = a.submission?.score != nil && a.submission?.workflowState == "graded"
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).lineLimit(1)
                Text(a.dueAt.map { L("마감 {0}", Fmt.date($0)) } ?? L("마감일 없음")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Badge(text: status.label, color: status.color)
            if graded {
                Text("\(Fmt.score(a.submission?.score)) / \(Fmt.score(a.pointsPossible))")
                    .monospacedDigit()
                    .frame(width: 110, alignment: .trailing)
            } else if a.omitFromFinalGrade != true, (a.pointsPossible ?? 0) > 0 {
                HStack(spacing: 4) {
                    TextField(L("예상"), text: Binding(get: { whatIf[a.id] ?? "" }, set: { whatIf[a.id] = $0.isEmpty ? nil : $0 }))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 60)
                        .multilineTextAlignment(.trailing)
                    Text("/ \(Fmt.score(a.pointsPossible))").monospacedDigit()
                }
                .frame(width: 110, alignment: .trailing)
            } else {
                Text("-").frame(width: 110, alignment: .trailing)
            }
        }
    }
}

enum GradeCalculator {
    struct Result {
        var total: Double?
        var groups: [Int: Double?]
    }

    static func compute(_ groups: [AssignmentGroup], weighted: Bool, overrides: [Int: Double]) -> Result {
        var groupPct: [Int: Double?] = [:]
        var earnedAll = 0.0, possibleAll = 0.0
        var weightedSum = 0.0, weightUsed = 0.0

        for g in groups {
            var earned = 0.0, possible = 0.0
            for a in g.assignments ?? [] {
                guard a.omitFromFinalGrade != true, a.submission?.excused != true,
                      let pts = a.pointsPossible, pts > 0 else { continue }
                let real = (a.submission?.workflowState == "graded") ? a.submission?.score : nil
                guard let score = overrides[a.id] ?? real else { continue }
                earned += score
                possible += pts
            }
            let pct: Double? = possible > 0 ? earned / possible * 100 : nil
            groupPct[g.id] = pct
            earnedAll += earned
            possibleAll += possible
            if let pct, let w = g.groupWeight, w > 0 {
                weightedSum += pct * w
                weightUsed += w
            }
        }
        let total: Double?
        if weighted {
            total = weightUsed > 0 ? weightedSum / weightUsed : nil
        } else {
            total = possibleAll > 0 ? earnedAll / possibleAll * 100 : nil
        }
        return Result(total: total, groups: groupPct)
    }
}
