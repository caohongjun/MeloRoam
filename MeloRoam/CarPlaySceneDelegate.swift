import CarPlay
import UIKit

/// Handles CarPlay scene connection and disconnection. One session is kept per connection and
/// torn down on disconnect so reconnecting never duplicates observers or playback state.
@MainActor
final class CarPlaySceneDelegate: NSObject, CPTemplateApplicationSceneDelegate {
    private var session: CarPlaySession?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        session?.disconnect()
        let session = CarPlaySession(interfaceController: interfaceController)
        self.session = session
        session.connect()
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        session?.disconnect()
        session = nil
    }
}
