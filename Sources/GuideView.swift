import SwiftUI
import AppKit

private struct GuideStep: Identifiable {
    let id: Int
    let title: String
    let text: String
    let section: Section
    let icon: String
}
private struct ResourceLink: Identifiable {
    let title: String
    let detail: String
    let url: String
    var id: String { title }
}
struct GuideView: View {
    @EnvironmentObject var store: LauncherStore
    @State private var completed: Set<Int> = []
    private let steps = [
        GuideStep(id: 1,title: "Add a game",text: "Open Library, press +, then paste a Roblox game link or place ID. Star your favorites and press Play to launch.",section: .library,icon: "square.grid.2x2"),
        GuideStep(id: 2,title: "Arrange your window",text: "In Appearance, switch between sidebar and top navigation, choose cards or a list, and preview a color, image or silent video. Apply when it looks right.",section: .appearance,icon: "rectangle.on.rectangle"),
        GuideStep(id: 3,title: "Choose Roblox assets",text: "In Roblox Mods, pick a font and a sound, or use your own TTF/OTF font and OGG sound. Skies, Cursors and Shaders have their own tabs. Brick Clatter targets the legacy death sound. Some games use their own assets.",section: .mods,icon: "shippingbox"),
        GuideStep(id: 4,title: "Build and launch",text: "Use Build modded copy and review the confirmation. Quit Roblox before launching the copy. Your original installation stays in Applications.",section: .mods,icon: "play.circle"),
        GuideStep(id: 5,title: "Find a server",text: "In Servers, enter a place ID and browse public servers. Rejoin your last selected instance if it is still open. Region lookup is optional and uses a third-party service.",section: .servers,icon: "network"),
        GuideStep(id: 6,title: "Style Nova",text: "Theme Studio controls colors, fonts and shader effects in Nova. Cursor Lab changes the pointer overlay and click effects inside Nova. To change how Roblox looks, open Shaders.",section: .themes,icon: "paintpalette")
    ]
    private let resources = [
        ResourceLink(title: "Google Fonts",detail: "Fonts · check the font’s license",url: "https://fonts.google.com/"),
        ResourceLink(title: "OpenGameArt",detail: "Search for cursor PNGs and textures · licenses vary",url: "https://opengameart.org/"),
        ResourceLink(title: "Kenney Assets",detail: "Game UI and graphics · check each pack’s terms",url: "https://kenney.nl/assets"),
        ResourceLink(title: "Freesound",detail: "Sound effects · check attribution and license",url: "https://freesound.org/"),
        ResourceLink(title: "Roblox deep links",detail: "Official information about game links",url: "https://create.roblox.com/docs/production/promotion/deeplinks")
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading,spacing: 16) {
                Panel {
                    VStack(alignment: .leading,spacing: 12) {
                        Eyebrow(text: "Getting started")
                        Text("Nova walkthrough").font(store.font(23,.bold))
                        Text("\(completed.count) of \(steps.count) steps checked · progress lasts for this visit")
                            .font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                        ProgressView(value: Double(completed.count),total: Double(steps.count)).tint(store.accent)
                        ForEach(steps) { step in
                            HStack(alignment: .top,spacing: 12) {
                                Button {
                                    if completed.contains(step.id) { completed.remove(step.id) } else { completed.insert(step.id) }
                                } label: {
                                    Image(systemName: completed.contains(step.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 19)).foregroundStyle(store.accent)
                                }.buttonStyle(.plain).help("Mark step complete")
                                VStack(alignment: .leading,spacing: 4) {
                                    Text("\(step.id). \(step.title)").font(store.font(15,.bold))
                                    Text(step.text).font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                                    NovaButton(title: "Open \(step.section.rawValue)",icon: step.icon) { store.navigate(step.section) }
                                }
                            }
                            Divider().opacity(0.4)
                        }
                    }
                }
                Panel {
                    VStack(alignment: .leading,spacing: 12) {
                        Label("Find more assets",systemImage: "link").font(store.font(19,.bold))
                        Text("Check each creator’s license before using a file. Nova accepts PNG cursors, TTF/OTF fonts and OGG sounds.")
                            .font(store.font(13)).foregroundStyle(.white.opacity(0.74))
                        ForEach(resources) { item in
                            HStack {
                                VStack(alignment: .leading,spacing: 4) {
                                    Text(item.title).font(store.font(14,.semibold))
                                    Text(item.detail).font(store.font(12)).foregroundStyle(.white.opacity(0.74))
                                }
                                Spacer()
                                NovaButton(title: "Visit",icon: "arrow.up.right") {
                                    if let url = URL(string: item.url) { NSWorkspace.shared.open(url) }
                                }
                            }
                            Divider().opacity(0.35)
                        }
                    }
                }
            }.padding(28)
        }
    }
}
