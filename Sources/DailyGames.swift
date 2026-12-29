import SwiftUI

private struct DailySet {
    let word: String
    let riddle: String
    let answer: String
    let hint: String
    static let sets = [
        Self(word: "COMET", riddle: "I have a face and two hands, but no arms or legs. What am I?", answer: "clock", hint: "You might hang me on a wall."),
        Self(word: "PLANET", riddle: "I get wetter as I dry you. What am I?", answer: "towel", hint: "You use me after a shower."),
        Self(word: "GARDEN", riddle: "I have keys but open no locks. I have a space but no room. What am I?", answer: "keyboard", hint: "You type on me."),
        Self(word: "ROCKET", riddle: "I have a neck but no head, and wear a cap. What am I?", answer: "bottle", hint: "I hold a drink."),
        Self(word: "PEBBLE", riddle: "I follow you in sunlight and disappear in darkness. What am I?", answer: "shadow", hint: "I copy your outline."),
        Self(word: "CLOUD", riddle: "The more you take away from me, the bigger I get. What am I?", answer: "hole", hint: "Dig in the ground."),
        Self(word: "ORBIT", riddle: "I have a spine and many pages, but no bones. What am I?", answer: "book", hint: "You read me."),
        Self(word: "FLOWER", riddle: "I can fill a room but take up no space. What am I?", answer: "light", hint: "A lamp makes me."),
        Self(word: "FOREST", riddle: "I have a bed but never sleep, and a mouth but never eat. What am I?", answer: "river", hint: "Water flows through me."),
        Self(word: "CIRCLE", riddle: "I am full of holes but can still hold water. What am I?", answer: "sponge", hint: "You can use me to clean."),
        Self(word: "CASTLE", riddle: "I have one eye but cannot see. What am I?", answer: "needle", hint: "Thread goes through me."),
        Self(word: "ISLAND", riddle: "I go up but never come back down. What am I?", answer: "age", hint: "Everyone gains it over time.")
    ]
    static func today(_ date: Date, calendar: Calendar = .current) -> (Self, Int) {
        let origin = calendar.date(from: DateComponents(year: 2024, month: 1, day: 1)) ?? date
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: origin), to: calendar.startOfDay(for: date)).day ?? 0
        let index = ((days % sets.count) + sets.count) % sets.count
        return (sets[index], days)
    }
    func scrambled(seed: Int) -> String {
        let letters = Array(word)
        guard letters.count > 1 else { return word }
        let shift = ((seed % (letters.count - 1)) + (letters.count - 1)) % (letters.count - 1) + 1
        let rotated = Array(letters[shift...]) + Array(letters[..<shift])
        return String(rotated.reversed()) == word ? String(rotated) : String(rotated.reversed())
    }
}

struct DailyGamesView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var answers = ["", "", ""]
    @State private var messages = ["", "", ""]
    @State private var hints = Set<Int>()
    @State private var shownDay = Calendar.current.startOfDay(for: Date())
    private func progress(_ date: Date) -> DailyChallengeProgress {
        (store.state.dailyChallenges ?? DailyChallengeProgress(day: date)).forDay(date)
    }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let date = timeline.date
            let (set, seed) = DailySet.today(date)
            let current = progress(date)
            let number = 10 + ((seed % 81) + 81) % 81
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Panel {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Daily arcade", systemImage: "calendar.badge.clock").font(store.font(21,.bold))
                            Text("\(current.completed.count)/3 completed · \(current.streak) day streak")
                                .font(store.font(14,.medium)).foregroundStyle(store.accent)
                            Text("Play three challenges each day. They refresh at local midnight and work offline.")
                                .font(store.font(12)).foregroundStyle(.white.opacity(0.65))
                        }
                    }
                    challenge(0, title: "Word scramble", prompt: set.scrambled(seed: seed), hint: "The answer uses every letter.", answer: set.word, date: date)
                    challenge(1, title: "Riddle", prompt: set.riddle, hint: set.hint, answer: set.answer, date: date)
                    challenge(2, title: "Number pattern", prompt: "\(number), \(number + 3), \(number + 6), ?", hint: "Add 3 each time.", answer: String(number + 9), date: date)
                    NovaButton(title: "Open AI Guess", icon: "sparkles") { store.navigate(.ai) }
                }.padding(28)
            }
            .onChange(of: Calendar.current.startOfDay(for: date)) { _, day in
                shownDay = day; answers = ["", "", ""]; messages = ["", "", ""]; hints = []
            }
        }
    }
    private func challenge(_ index: Int, title: String, prompt: String, hint: String, answer: String, date: Date) -> some View {
        let done = progress(date).completed.contains(index)
        return Panel {
            VStack(alignment: .leading, spacing: 10) {
                Label(title, systemImage: done ? "checkmark.circle.fill" : "gamecontroller").font(store.font(18,.bold))
                Text(prompt).font(store.font(16)).textSelection(.enabled)
                if done {
                    Text("Completed").font(store.font(12,.medium)).foregroundStyle(store.accent)
                } else {
                    TextField("Your answer", text: $answers[index]).textFieldStyle(.roundedBorder)
                        .onSubmit { check(index, answer: answer, date: date) }
                    HStack {
                        NovaButton(title: "Check", icon: "checkmark", primary: true) { check(index, answer: answer, date: date) }
                        NovaButton(title: "Hint", icon: "lightbulb") { if hints.contains(index) { hints.remove(index) } else { hints.insert(index) } }
                    }
                    if hints.contains(index) { Text(hint).font(store.font(12)).foregroundStyle(store.accent) }
                    if !messages[index].isEmpty { Text(messages[index]).font(store.font(12)).foregroundStyle(.white.opacity(0.65)) }
                }
            }
        }
    }
    private func check(_ index: Int, answer: String, date: Date) {
        let guess = answers[index].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !guess.isEmpty else { return }
        guard guess.caseInsensitiveCompare(answer) == .orderedSame else { messages[index] = "Try again."; return }
        var p = progress(date)
        p.finish(index, on: date)
        store.state.dailyChallenges = p
        store.saveNow()
        store.sound()
    }
}
