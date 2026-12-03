import AVFoundation

enum RecordingSilenceDetector {
    /// Test for empty or all-zero audio. Even one nonzero sample is enough to
    /// send the take to recognition, so whispering needs no volume threshold.
    static func isSilent(_ url: URL) throws -> Bool {
        try Task.checkCancellation()
        if try url.resourceValues(forKeys: [.fileSizeKey]).fileSize == 0 { return true }
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard file.length > 0 else { return true }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096),
              let channels = buffer.floatChannelData else {
            throw CocoaError(.fileReadCorruptFile)
        }

        while file.framePosition < file.length {
            try Task.checkCancellation()
            try file.read(into: buffer, frameCount: buffer.frameCapacity)
            guard buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
            for channel in 0..<Int(buffer.format.channelCount) {
                let samples = UnsafeBufferPointer(start: channels[channel], count: Int(buffer.frameLength))
                if samples.contains(where: { $0 != 0 }) { return false }
            }
        }
        return true
    }
}
