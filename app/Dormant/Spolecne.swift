import Foundation

/// Společná instance, ke které se dostane delegát aplikace i obsluha
/// notifikací. Je `lazy`, takže v testech vznikne jen když se jí někdo dotkne.
enum Spolecne {
    @MainActor static let store = StavStore()
}
