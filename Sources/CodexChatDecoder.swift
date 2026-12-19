import Foundation
import libzstd

// Keep compressed and decoded input bounded while reading the rollout.
final class CodexChatDecoder {
    private let file: FileHandle
    private let stream: OpaquePointer
    private var input = Data()
    private var inputPosition = 0
    private var inputEnded = false
    private var frameRemaining = 1

    init(file: FileHandle) throws {
        guard let stream = ZSTD_createDStream() else { throw CodexChatStore.StoreError.invalidSession }
        guard ZSTD_isError(ZSTD_initDStream(stream)) == 0 else {
            ZSTD_freeDStream(stream)
            throw CodexChatStore.StoreError.invalidSession
        }
        self.file = file
        self.stream = stream
    }

    deinit {
        ZSTD_freeDStream(stream)
    }

    func read(upToCount size: Int) throws -> Data? {
        var output = Data(count: size)
        while true {
            if inputPosition == input.count && !inputEnded {
                input = try file.read(upToCount: 65536) ?? Data()
                inputPosition = 0
                inputEnded = input.isEmpty
            }
            if inputEnded && frameRemaining == 0 { return nil }
            let (remaining, written) = input.withUnsafeBytes { source in
                output.withUnsafeMutableBytes { destination in
                    var inBuffer = ZSTD_inBuffer(src: source.baseAddress, size: source.count, pos: inputPosition)
                    var outBuffer = ZSTD_outBuffer(dst: destination.baseAddress, size: destination.count, pos: 0)
                    let remaining = ZSTD_decompressStream(stream, &outBuffer, &inBuffer)
                    inputPosition = inBuffer.pos
                    return (remaining, outBuffer.pos)
                }
            }
            guard ZSTD_isError(remaining) == 0 else { throw CodexChatStore.StoreError.invalidSession }
            frameRemaining = remaining
            if written > 0 {
                output.count = written
                return output
            }
            if inputEnded && remaining != 0 { throw CodexChatStore.StoreError.invalidSession }
        }
    }
}
