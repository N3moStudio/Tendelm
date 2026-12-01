# Reuse Tendelm’s native glass selection

Tendelm uses two SwiftUI controls. The primary navigation uses `TabView` and `Tab`. The Appearance screen uses a segmented `Picker`. A selected tab or segment exists at launch. iOS owns the indicator, its shape, and the transition between selections.

## Primary navigation

This is the navigation portion of Tendelm’s root view. Each destination owns its existing navigation stack. In another app, substitute its destination views and SF Symbols. Tendelm’s theme modifier and day-completion celebration are app-specific.

```swift
TabView {
    Tab("Today", systemImage: "list.bullet.clipboard") {
        TodayView()
    }
    Tab("Overview", systemImage: "square.grid.2x2") {
        OverviewView()
    }
    Tab("Time since", systemImage: "leaf") {
        TimeSinceView()
    }
    Tab("Settings", systemImage: "gearshape") {
        SettingsView()
    }
}
```

If a router or deep link selects a tab, retain the router’s selection binding. Use `TabView(selection: $selectedTab)` and supply the corresponding `value:` on every `Tab`. Keep each identity stable so navigation history survives tab changes.

## Selection within one screen

Tendelm’s Appearance screen binds the picker directly to the persisted preference. The selection is also the value the app uses to choose its appearance.

```swift
@AppStorage("personal.appearance") private var appearance: AppAppearance = .system

// In the view body
Picker("Appearance", selection: $appearance) {
    Text("System").tag(AppAppearance.system)
    Text("Light").tag(AppAppearance.light)
    Text("Dark").tag(AppAppearance.dark)
}
.pickerStyle(.segmented)
.accessibilityIdentifier("appearance.display")
```

Here `AppAppearance` is Tendelm’s string-backed enum. In another app, use its own type and persisted key. Keep transient filters in the app’s existing state.

## Glass setup

Build with the iOS 26 SDK or newer and run on a supported OS for the native Liquid Glass treatment. Preserve the app’s deployment target. The `Tab` spelling above is available from iOS 18. Apps supporting older systems can keep their compatible `.tabItem` implementation on those systems.

Tendelm applies the app tint to its root content. At the start of the function that installs legacy UIKit navigation and tab-bar appearances, it uses the guard below. This belongs inside the legacy styling function, where it leaves the rest of the UI intact.

```swift
if #available(iOS 26.0, *) { return }
```

## Optional tap-only glide from Arithen

Arithen’s Library dock has a different idle behavior. The selected label keeps its accent. A single decorative capsule appears when the user switches items, travels for about 0.28 seconds, and fades over 0.12 seconds. The following reusable adaptation keeps the timing, geometry, and rapid-tap guard. Compile it with Xcode 26 or newer. It uses SwiftUI animation completion APIs available on iOS 17 or newer. Supply unique items and a selection contained in the list.

```swift
import SwiftUI

@available(iOS 17.0, *)
struct TransientGlassSelector<Item: Hashable>: View {
    let items: [Item]
    @Binding var selection: Item
    let label: (Item) -> Label<Text, Image>

    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var destination: Item?
    @State private var flight: UUID?
    private let gap: CGFloat = 4

    var body: some View {
        HStack(spacing: gap) {
            ForEach(items, id: \.self) { item in
                Button { choose(item) } label: {
                    label(item)
                        .foregroundStyle(item == selection ? Color.accentColor : Color.secondary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == selection ? .isSelected : [])
            }
        }
        .background {
            GeometryReader { proxy in
                if let index = items.firstIndex(of: destination ?? selection) {
                    let slot = direction == .rightToLeft ? items.count - 1 - index : index
                    let width = max(0, (proxy.size.width - CGFloat(items.count - 1) * gap) / CGFloat(items.count))
                    pill
                        .frame(width: width, height: proxy.size.height)
                        .position(x: width / 2 + CGFloat(slot) * (width + gap),
                                  y: proxy.size.height / 2)
                        .opacity(flight != nil && !reduceMotion ? 1 : 0)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .onChange(of: selection) { _, newSelection in
            if destination != newSelection {
                flight = nil
                destination = newSelection
            }
        }
    }

    @ViewBuilder private var pill: some View {
        if reduceTransparency || contrast == .increased {
            Capsule().fill(Color(uiColor: .secondarySystemBackground))
                .overlay(Capsule().strokeBorder(Color.primary, lineWidth: 1))
        } else if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.regular.tint(Color.accentColor.opacity(0.08)), in: Capsule())
        } else {
            Capsule().fill(.regularMaterial)
        }
    }

    private func choose(_ item: Item) {
        guard item != selection else { return }
        if destination == nil { destination = selection }
        selection = item
        guard !reduceMotion else {
            flight = nil
            destination = item
            return
        }
        let id = UUID()
        flight = id
        withAnimation(.smooth(duration: 0.28), completionCriteria: .removed) {
            destination = item
        } completion: {
            guard flight == id else { return }
            withAnimation(.easeOut(duration: 0.12)) { flight = nil }
        }
    }
}
```

For example, use this inside a screen that already owns a `@State private var mode` of your app’s `Mode` type.

```swift
TransientGlassSelector(items: [.list, .cards], selection: $mode) { choice in
    switch choice {
    case .list: Label("List", systemImage: "list.bullet")
    case .cards: Label("Cards", systemImage: "rectangle.grid.1x2")
    }
}
```

**Prompt for this exact feel**

> Reproduce Arithen Library’s tap-only glass pill in the control I specify. At rest show the selected item through its accent and accessible selected state. Keep the decorative capsule invisible. On a tap that changes selection, show one shared glass capsule at the old slot, retarget its position to the new slot with SwiftUI’s smooth 0.28-second animation, then fade it out over 0.12 seconds. A new tap during travel must retarget the same capsule from its current position. Guard animation completions so an old completion cannot hide a newer movement. Keep the capsule behind the labels, hidden to accessibility and unable to intercept input. Preserve the app’s existing state, routes, and accent. Mirror positions for right-to-left layout. Honor Reduce Motion with an immediate selection change, and use legible fallback surfaces for Reduce Transparency, Increased Contrast and older iOS. Verify initial state, rapid taps, tapping the active item, external selection changes, VoiceOver labels and Reduce Motion. Use the native navigation bar for screens where only ordinary system tab behavior is intended.

## Prompt for native system tabs

> Implement Tendelm’s native iOS glass selection in this app. Inspect the current navigation and preserve its tab labels, SF Symbols, routes, deep links, selected state, and each tab’s navigation history. Use SwiftUI TabView with Tab for primary destinations. For a small set of modes within one screen, use a segmented Picker bound to the existing state. Build with the iOS 26 SDK or newer and preserve the deployment target and compatible navigation on older systems.
>
> Let the system draw and animate the selected indicator. Keep the existing accent color, accessible names, and content layout. Remove any duplicate selection capsule and scope legacy bar appearance or opaque toolbar styling to older systems wherever it interferes with native glass. Keep independent actions such as Save, Undo, and Delete as buttons.
>
> Verify the initial selection, rapid taps, switching away from a pushed screen and returning, programmatic deep links if present, light and dark appearances, Reduce Motion, and usable labels at large text sizes. Report the simulators and OS versions used. If the design specifically requires a completely invisible indicator until the first interaction, flag that as a custom requirement. Tendelm starts with a selected destination.

[Root tab implementation](../Tendelm/Views/ContentView.swift) · [Appearance picker](../Tendelm/Views/Settings/AppearanceView.swift) · [Theme and legacy bar appearance](../Packages/TendelmCore/Sources/TendelmCore/Design/TendelmThemeModifier.swift) · [Apple’s Liquid Glass adoption guide](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
