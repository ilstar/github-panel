import SwiftUI
import AppKit

/// Width rules for the pull request list on the left of the main window.
/// The width is kept in UserDefaults so it survives selection changes and relaunches.
enum ListPaneLayout {
    static let dashboardDefaultsKey = "GithubPanel.dashboardMode"
    static let widthDefaultsKey = "GithubPanel.listPaneWidth"
    static let defaultWidth: CGFloat = 400
    /// Narrow enough to leave the pull request more room on small screens, wide enough for a My PRs card's
    /// number, age and status chips on one line.
    static let minWidth: CGFloat = 360
    static let maxWidth: CGFloat = 760
    static let minDetailWidth: CGFloat = 420
    static let dividerWidth: CGFloat = 1
    /// The narrowest window that fits both panes at their minimum widths.
    static let minWindowWidth: CGFloat = minWidth + dividerWidth + minDetailWidth
    /// The size a new main window opens at: the list at its default width with plenty of room for the pull request.
    static let defaultWindowSize = CGSize(width: 1360, height: 880)

    /// Keeps the list within its limits and leaves room for the detail pane.
    static func clampedWidth(_ width: CGFloat, totalWidth: CGFloat) -> CGFloat {
        let roomForList = totalWidth - minDetailWidth - dividerWidth
        let upperBound = max(minWidth, min(maxWidth, roomForList))
        return min(max(width, minWidth), upperBound)
    }
}

/// The gap between the sidebar and the pull request pane. It draws nothing, and resizes the list when dragged.
struct ListPaneDivider: View {
    @Binding var width: Double
    let totalWidth: CGFloat
    @State private var dragStartWidth: Double?

    var body: some View {
        Color.clear
            .frame(width: ListPaneLayout.dividerWidth)
            .frame(maxHeight: .infinity)
            .overlay(
                Color.clear
                    .frame(width: 8)
                    .contentShape(Rectangle())
                    .onHover { isHovering in
                        if isHovering {
                            NSCursor.resizeLeftRight.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { value in
                                let start = dragStartWidth ?? width
                                dragStartWidth = start
                                width = Double(ListPaneLayout.clampedWidth(CGFloat(start) + value.translation.width,
                                                                           totalWidth: totalWidth))
                            }
                            .onEnded { _ in
                                dragStartWidth = nil
                            }
                    )
            )
            .zIndex(1)
    }
}

/// The board behind the whole main window: one color, with two floating panels on it, the sidebar
/// and the pull request pane. Both panels have the same corners and edges, and the same gap to the
/// window's edges and to each other.
struct WindowBackdrop<Sidebar: View>: View {
    let listPaneWidth: Double
    var dashboardMode = false
    @ViewBuilder let sidebar: () -> Sidebar

    static var panelShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.sidebarCornerRadius, style: .continuous)
    }

    var body: some View {
        GeometryReader { proxy in
            let listWidth = ListPaneLayout.clampedWidth(listPaneWidth, totalWidth: proxy.size.width)
            let detailLeading = listWidth + ListPaneLayout.dividerWidth
            ZStack(alignment: .topLeading) {
                Theme.windowBackground
                if dashboardMode {
                    sidebar().padding(Theme.sidebarInset)
                } else {
                    sidebar()
                        .frame(width: listWidth - Theme.sidebarInset * 2 + ListPaneLayout.dividerWidth)
                        .padding(Theme.sidebarInset)
                    Theme.contentBackground
                        .clipShape(Self.panelShape)
                        .glassEdges(in: Self.panelShape, shadowRadius: 18)
                        .padding([.top, .trailing, .bottom], Theme.sidebarInset)
                        .padding(.leading, detailLeading)
                }
            }
        }
    }
}
