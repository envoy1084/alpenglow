import AppKit
import EngineMac

@main
enum Startup {
    @MainActor static func main() {
        guard let resources = Bundle.main.resourceURL else { fatalError("Alpenglow needs its bundle.") }
        do {
            if try SoundCapture.runIfAsked(resources: resources) { return }
            if try Capture.runIfAsked(resources: resources) { return }
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
