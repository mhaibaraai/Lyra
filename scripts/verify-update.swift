import CryptoKit
import Foundation

let args = CommandLine.arguments
let archive = try Data(contentsOf: URL(fileURLWithPath: args[1]))
guard let signature = Data(base64Encoded: args[2]), let key = Data(base64Encoded: args[3]),
    try Curve25519.Signing.PublicKey(rawRepresentation: key).isValidSignature(signature, for: archive)
else {
    print("The archive signature does not match SUPublicEDKey")
    exit(1)
}
