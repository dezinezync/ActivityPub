//
//  APKeyManager.swift
//
//
//  Created by Nikhil Nigade on 28/08/24.
//

import _CryptoExtras

/// Generic key manager utility for generating public and private keys for your local actors
public class ActivityPubKeyManager {
  /// Generates an RSA key pair of 2048 bits, which is what other servers verify signatures with.
  /// - Returns: both keys as PEM.
  public static func generateRSAKeyPair() throws -> (privateKey: String, publicKey: String) {
    let privateKey = try _RSA.Signing.PrivateKey(keySize: .bits2048)
    
    return (privateKey: privateKey.pemRepresentation, publicKey: privateKey.publicKey.pemRepresentation)
  }
  
  /// Generates an RSA key pair. It never made ECDSA keys.
  @available(*, deprecated, renamed: "generateRSAKeyPair()", message: "It makes RSA keys, and always did")
  public static func generateECDSAKeyPair() throws -> (privateKey: String, publicKey: String) {
    try generateRSAKeyPair()
  }
}
