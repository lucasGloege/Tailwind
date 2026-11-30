import Foundation

/// Minimal protobuf wire-format writer — just the primitives Google Flights'
/// `tfs` parameter needs (varints, length-delimited strings, nested messages).
/// Mirrors `fli/search/_proto.py`.
struct ProtoWriter {
    private(set) var data = Data()

    mutating func varint(_ value: UInt64) {
        var v = value
        while true {
            let byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 {
                data.append(byte | 0x80)
            } else {
                data.append(byte)
                return
            }
        }
    }

    mutating func tag(_ field: Int, wire: Int) {
        varint(UInt64((field << 3) | wire))
    }

    mutating func varintField(_ field: Int, _ value: UInt64) {
        tag(field, wire: 0)
        varint(value)
    }

    mutating func bytesField(_ field: Int, _ bytes: Data) {
        tag(field, wire: 2)
        varint(UInt64(bytes.count))
        data.append(bytes)
    }

    mutating func stringField(_ field: Int, _ string: String) {
        bytesField(field, Data(string.utf8))
    }

    mutating func messageField(_ field: Int, _ build: (inout ProtoWriter) -> Void) {
        var nested = ProtoWriter()
        build(&nested)
        bytesField(field, nested.data)
    }
}

extension Data {
    /// URL-safe base64 with padding stripped, as Google's `tfs` values use.
    func base64URLEncodedUnpadded() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
