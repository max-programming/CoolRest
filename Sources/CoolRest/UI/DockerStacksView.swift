import SwiftUI

struct DockerStacksView: View {
    let monitor: ThermalMonitor
    let back: () -> Void

    @State private var hoveredStack: String?

    private var rowCount: Int { monitor.dockerStacks.reduce(0) { $0 + $1.containers.count + 1 } }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Docker", back: back)
                .padding(EdgeInsets(top: 12, leading: Theme.inset, bottom: 12, trailing: Theme.inset))

            SectionDivider()

            if monitor.dockerStacks.isEmpty {
                VStack(spacing: 12) {
                    DotGridView(glyph: .idle, size: 44)
                    Text("Nothing running")
                        .font(Theme.body)
                        .foregroundStyle(Theme.text2)
                    Text("Compose stacks and containers show up here.")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.text3)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
            } else {
                Group {
                    if rowCount > 11 {
                        ScrollView { stacks }.frame(height: 340)
                    } else {
                        stacks
                    }
                }

                SectionDivider()

                HStack(spacing: 8) {
                    if monitor.isStoppingDocker {
                        DotSpinner(size: 11, color: Theme.text2)
                    }
                    Text(monitor.isStoppingDocker ? "Stopping containers…" : "\(monitor.dockerContainers.count) running")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.text3)
                    Spacer()
                    Button {
                        monitor.stopAllDocker()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "stop.fill").font(.system(size: 9, weight: .bold))
                            Text("Stop all")
                        }
                    }
                    .buttonStyle(PillButtonStyle(kind: .destructive))
                    .disabled(monitor.isStoppingDocker)
                }
                .padding(12)
            }
        }
    }

    private var stacks: some View {
        VStack(spacing: 2) {
            ForEach(monitor.dockerStacks) { stack in
                stackSection(stack)
            }
        }
        .padding(6)
    }

    private func stackSection(_ stack: DockerStack) -> some View {
        let hovered = hoveredStack == stack.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                DotGridView(glyph: .stack, size: 10, color: Theme.amber, unlitOpacity: 0)
                Text(stack.name)
                    .font(Theme.captionMedium)
                    .foregroundStyle(Theme.text1)
                    .lineLimit(1)
                Text("\(stack.containers.count)")
                    .font(Theme.monoCaption)
                    .foregroundStyle(Theme.text3)
                Spacer(minLength: 6)
                if hovered {
                    Button("Stop") { monitor.stopDockerStack(stack) }
                        .buttonStyle(PillButtonStyle(kind: .destructive, compact: true))
                        .disabled(monitor.isStoppingDocker)
                        .transition(.opacity)
                }
            }
            .frame(height: 28)
            .padding(.horizontal, 10)

            ForEach(stack.containers) { container in
                HStack(spacing: 10) {
                    Circle()
                        .fill(container.status.hasPrefix("Up") ? Theme.cool : Theme.text3)
                        .frame(width: 5, height: 5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(container.name)
                            .font(Theme.body)
                            .foregroundStyle(Theme.text1)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(container.image)
                            .font(Theme.monoCaption)
                            .foregroundStyle(Theme.text3)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 8)
                    Text(container.status.replacingOccurrences(of: "Up ", with: "up "))
                        .font(Theme.caption)
                        .foregroundStyle(Theme.text3)
                        .lineLimit(1)
                        .fixedSize()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
        }
        .padding(.bottom, 4)
        .hoverHighlight(hovered)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { hoveredStack = stack.id } else if hoveredStack == stack.id { hoveredStack = nil }
        }
        .animation(Motion.hover, value: hovered)
    }
}
