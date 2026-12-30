//
//  Data+Crypto.swift
//  ActivityPub
//
//  Created by Nikhil Nigade on 30/10/24.
//

import Foundation
import Crypto

public extension Data {
  @available(*, deprecated, message: "Use SHA256.hash(data:), or APRequestSigner.digest(of:) for a Digest header")
  func sha256Data() -> Data? {
    let digest = SHA256.hash(data: self)
    
    return Data(digest)
  }
}
