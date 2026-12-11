// The Mac's side of the shared layout: Codenotch's flares (SettingsOrb) name the edge their own way.
import AkiSidebar

extension SidebarLayout {
    var notchEdge: NotchEdge {
        switch edge {
        case .left: .left
        case .right: .right
        case .top: .top
        case .bottom: .bottom
        }
    }
}
