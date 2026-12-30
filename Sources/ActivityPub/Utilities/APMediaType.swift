//
//  APMediaType.swift
//  ActivityPub
//
//  The media types of the files that posts and profiles link to.
//  Created 30/12/26.
//

import Foundation

/// Finds the media type of a file from the end of its URL.
public enum APMediaType {
  private static let types: [String: String] = [
    "jpg": "image/jpeg",
    "jpeg": "image/jpeg",
    "jpe": "image/jpeg",
    "jfif": "image/jpeg",
    "png": "image/png",
    "apng": "image/apng",
    "gif": "image/gif",
    "webp": "image/webp",
    "avif": "image/avif",
    "heic": "image/heic",
    "heif": "image/heif",
    "jxl": "image/jxl",
    "svg": "image/svg+xml",
    "bmp": "image/bmp",
    "tif": "image/tiff",
    "tiff": "image/tiff",
    "mp4": "video/mp4",
    "m4v": "video/mp4",
    "mov": "video/quicktime",
    "webm": "video/webm",
    "ogv": "video/ogg",
    "mp3": "audio/mpeg",
    "m4a": "audio/mp4",
    "ogg": "audio/ogg",
    "wav": "audio/wav"
  ]
  
  /// The media type for a file extension, in any case and without its dot.
  /// - Returns: `nil` for an extension that is empty or not known. `image/` and the extension is not
  ///   a type: there is no `image/jpg`.
  public static func type(forExtension pathExtension: String) -> String? {
    types[pathExtension.lowercased()]
  }
  
  /// The media type of the file at `url`, whatever its query says.
  public static func type(of url: URL) -> String? {
    type(forExtension: url.pathExtension)
  }
}
