import Foundation

/// Downloaded only during explicit local model setup.
enum Endpoints {
    enum HuggingFace {
        static let whisperModel = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q8_0.bin")!
    }
}
