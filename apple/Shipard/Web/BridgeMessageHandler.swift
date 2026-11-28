import ShipardKit
import WebKit

/// Napojení mostu na WebKit (#177 U44): handler zpráv `shipard` ve světě
/// stránky. Jen převádí zprávu a to, co o volajícím rámci ví WebKit, pro
/// dispečer v ShipardKit — ten rozhoduje a vždy odpovídá obálkou.
@MainActor
final class BridgeMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
    private let dispatcher: BridgeDispatcher
    private let policy: @MainActor () -> OriginPolicy

    init(dispatcher: BridgeDispatcher, policy: @escaping @MainActor () -> OriginPolicy) {
        self.dispatcher = dispatcher
        self.policy = policy
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        let frame = message.frameInfo
        let context = BridgeCallContext(
            pageURL: frame.request.url,
            origin: WebOrigin(
                scheme: frame.securityOrigin.protocol,
                host: frame.securityOrigin.host,
                port: frame.securityOrigin.port
            ),
            isMainFrame: frame.isMainFrame
        )
        let response = await dispatcher.handle(
            message: JSONValue(foundation: message.body),
            context: context,
            policy: policy()
        )
        // Vždy obálka, nikdy chybový řetězec — ten by v JS skončil jako Error
        // se zprávou, ne jako objekt s `code`.
        return (response.envelope.foundation, nil)
    }
}
