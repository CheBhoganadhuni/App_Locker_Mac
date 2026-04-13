import Foundation

struct LockedApp: Identifiable, Codable {
    let id: UUID
    var name: String
    var bundleID: String
    var iconData: Data?

    init(id: UUID = UUID(), name: String, bundleID: String, iconData: Data? = nil) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.iconData = iconData
    }
}
