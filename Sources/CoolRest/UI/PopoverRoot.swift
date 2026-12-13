import AppKit
import SwiftUI

enum PopoverRoute: Equatable {
    case overview
    case thermalDetail
    case dockerStacks
}

struct PopoverRoot: View {
    let monitor: ThermalMonitor
    @State var route: PopoverRoute = .overview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentHeight: CGFloat = 0
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            switch route {
            case .overview:
                OverviewView(
                    monitor: monitor,
                    openThermalDetail: { navigate(to: .thermalDetail) },
                    openDockerStacks: { navigate(to: .dockerStacks) },
                    openSettings: openSettings
                )
                .transition(pageTransition(edge: .leading))
            case .thermalDetail:
                ThermalDetailView(monitor: monitor, back: { navigate(to: .overview) })
                    .transition(pageTransition(edge: .trailing))
            case .dockerStacks:
                DockerStacksView(monitor: monitor, back: { navigate(to: .overview) })
                    .transition(pageTransition(edge: .trailing))
            }
        }
        .frame(width: Theme.popoverWidth)
        .background(Theme.popoverTint)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .background(PopoverWindowFitter(height: contentHeight))
        .onAppear {
            monitor.isPopoverOpen = true
            monitor.start()
        }
        .onDisappear {
            monitor.isPopoverOpen = false
            route = .overview
        }
    }

    private func navigate(to next: PopoverRoute) {
        withAnimation(Motion.resolve(Motion.page, reduceMotion: reduceMotion)) {
            route = next
        }
    }

    /// Pages push sideways like a navigation stack; Reduce Motion cross-fades instead.
    private func pageTransition(edge: Edge) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    private func openSettings() {
        NSApplication.shared.activate(ignoringOtherApps: true)
        openWindow(id: "settings")
    }
}

/// Ensures MenuBarExtra resizes smoothly when navigating between pages of different heights.
private struct PopoverWindowFitter: NSViewRepresentable {
    let height: CGFloat

    final class Coordinator {
        var height: CGFloat = 0
        var swiftUIResizes: Bool?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.height = height
        DispatchQueue.main.async { [weak view] in
            guard let window = view?.window, Self.needsFit(window, coordinator) else { return }
            switch coordinator.swiftUIResizes {
            case true?:
                return
            case false?:
                Self.fit(window, coordinator)
            case nil:
                let start = window.frame
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    guard coordinator.swiftUIResizes == nil else { return }
                    coordinator.swiftUIResizes = window.frame != start
                    if coordinator.swiftUIResizes == false {
                        Self.fit(window, coordinator)
                    }
                }
            }
        }
    }

    private static func needsFit(_ window: NSWindow, _ coordinator: Coordinator) -> Bool {
        coordinator.height > 0 && abs(window.contentRect(forFrameRect: window.frame).height - coordinator.height) > 1
    }

    private static func fit(_ window: NSWindow, _ coordinator: Coordinator) {
        guard needsFit(window, coordinator) else { return }
        let content = window.contentRect(forFrameRect: window.frame)
        let target = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: content.width, height: coordinator.height)).height
        var frame = window.frame
        frame.origin.y = frame.maxY - target
        frame.size.height = target
        window.setFrame(frame, display: true)
    }
}
