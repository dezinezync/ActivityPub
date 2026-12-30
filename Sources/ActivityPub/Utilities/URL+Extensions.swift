//
//  URL+Extensions.swift
//  ActivityPub
//
//  Created by Nikhil Nigade on 30/10/24.
//

#if os(Linux)
import Foundation

extension URL {
  func host() -> String? {
    guard let components = URLComponents(url: self, resolvingAgainstBaseURL: true) else {
      return nil
    }
    
    return components.host?.removingPercentEncoding
  }
}
#endif
