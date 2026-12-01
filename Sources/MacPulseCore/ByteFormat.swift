import Foundation

public enum ByteFormat {
    /// Taille lisible, en unités décimales.
    public static func string(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}
