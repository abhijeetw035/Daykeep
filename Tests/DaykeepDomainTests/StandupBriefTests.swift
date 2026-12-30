import DaykeepDomain
import Foundation
import Testing

struct StandupBriefTests {
    func brief(_ done: [String], next: [String] = [], blockers: [String] = [], _ wish: String? = nil) -> StandupBrief { StandupBrief(Standup(done: done, next: next, blockers: blockers).text, wish: wish) { _ in "Yesterday" } }
    func wrong(_ b: StandupBrief, _ done: String, next: String = "", blocked: String = "") -> [String] { b.problems(b.trimmed(Spoken(done: done, next: next, blocked: blocked))).map(\.words) }

    /// What a task really is decides, not whether a word is in it.
    @Test func fixReviewComments() {
        let b = brief(["Fix review comments"]); #expect(!b.done[0].lookedAt && b.facts.contains("- Fix review comments"))
        #expect(wrong(b, "Yesterday I fixed the review comments.").isEmpty && !wrong(b, "Yesterday I reviewed the comments.").isEmpty)
    }
    @Test func reviewSomeonesPR() {
        let b = brief(["Review Maya's PR"]); #expect(b.done[0].lookedAt && b.facts.contains("- Review Maya's PR"))
        #expect(wrong(b, "Yesterday I reviewed Maya's PR.").isEmpty && !wrong(b, "Yesterday I finished Maya's PR.").isEmpty)
    }
    @Test func understandAPR() {
        let b = brief(["PR #320 Search (understand it)"]); #expect(b.done[0].lookedAt && b.facts.contains("ONLY went through, did not finish: the PR about Search") && !b.facts.contains("320") && !b.facts.contains("understand"))
        #expect(wrong(b, "Yesterday I went through the Search PR.").isEmpty && !wrong(b, "Yesterday I finished the Search PR.").isEmpty && !wrong(b, "Yesterday the Search PR was finished.").isEmpty)
    }
    @Test func checkoutPage() {
        let b = brief(["Checkout page"]); #expect(!b.done[0].lookedAt && wrong(b, "Yesterday I finished the Checkout page.").isEmpty && !wrong(b, "Yesterday I checked the page.").isEmpty)
    }

    @Test func bothInOneSentence() {
        let b = brief(["PR #310 Invoices", "PR #312 Invoices export", "PR #315 Invoices", "PR #320 Search (understand it)", "Prepare standup notes"], next: ["Test on staging"])
        #expect(b.done.map(\.count) == [3, 1] && b.done[0].text == "Invoices") // and nothing about getting ready
        #expect(wrong(b, "Yesterday I finished three Invoices PRs, and went through the Search one.", next: "Today I'm testing on staging.").isEmpty)
        #expect(wrong(b, "Yesterday I went through Invoices and finished three PRs, Search too.").contains { $0.contains("Search") })
        #expect(wrong(b, "Yesterday I finished the Invoices PRs, and went through the Search one.").contains { $0.contains("three") })
        #expect(!wrong(b, "Yesterday I finished three Invoices PRs, and went through the Search one.", next: "I finished testing on staging.").isEmpty)
        #expect(!wrong(brief([], next: ["Search filters"]), "", next: "Today I started on search filters.").isEmpty && wrong(brief([], next: ["Search filters"]), "", next: "Today I need to start on search filters.").isEmpty)
    }

    @Test func numbersOnlyWhenTheyMatter() {
        #expect(wrong(brief(["PR #310 Invoices"]), "Yesterday I finished the Invoices PR #310.") == ["leave out the numbers"])
        let blocked = brief(["Send the build"], blockers: ["PR #512 Export, waiting for Tom"]); #expect(blocked.facts.contains("#512") && wrong(blocked, "Yesterday I sent the build.", blocked: "I'm blocked on PR #512.").isEmpty)
        let asked = brief(["PR #310 Invoices"], "with the PR numbers"); #expect(asked.facts.contains("[#310]") && wrong(asked, "Yesterday I finished the Invoices PR #310.").isEmpty)
        #expect(!brief(["PR #310 Invoices"], "without numbers please").facts.contains("310"))
        #expect(!brief(["Fix the rounding bug #204", "ABC-12 Clean up"]).facts.contains { $0.isNumber })
        #expect(brief(["Water 3 plants at 9.30"]).facts.contains("Water 3 plants at 9.30")) // other numbers stay
    }

    @Test func differentThingsAreNotJoined() {
        #expect(brief(["PR #1 Date formats", "PR #2 Date error format", "PR #3 Login: forms", "PR #4 Login (check)", "PR #5 Login"]).done.map(\.count) == [1, 1, 2, 1])
        #expect(brief(["Fix the standup card", "Collect notes for the standup by noon"]).done.map(\.text) == ["Fix the standup card"])
    }

    @Test func longSentencesAreSplit() {
        let b = brief(["a", "b"]), row = "Yesterday I " + String(repeating: "did this and ", count: 9) + "that."; #expect(wrong(b, row).contains { $0.contains("make it two") })
    }

    @Test func emptyPartsStayEmpty() {
        let b = brief([], next: ["Fix login"]); #expect(b.done.isEmpty && b.trimmed(Spoken(done: "Yesterday I slept.", next: "Today I'm fixing the login.", blocked: "Nothing")).text == "Today I'm fixing the login.\n\nNo blockers.")
        let free = StandupBrief("Worked on login, PR #12, then lunch") { _ in "" }; #expect(free.free == "Worked on login, PR, then lunch" && free.problems(Spoken(done: "I worked on the login PR.", next: "", blocked: "")).isEmpty)
        #expect(wrong(brief(["a b"]), "Yesterday " + String(repeating: "word ", count: 60)).contains { $0.contains("at most 45") } && wrong(brief(["a b"], "more detail please"), "Yesterday " + String(repeating: "word ", count: 60)).isEmpty)
    }
}
