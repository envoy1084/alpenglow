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
        let windowed = CommandLine.arguments.contains("--windowed")
        let saved: Settings? = SaveFolder.standard.read("Settings")
        GameHost.run(
            title: "Alpenglow", aspect: 1.54, minimum: NSSize(width: 960, height: 600),
            fullScreen: !windowed && (saved ?? Settings()).fullScreen
        ) { frame, gpu in
            let view = GameView(frame: frame, gpu: gpu, resources: resources)
            Rehearsal.startIfAsked(view)
            return view
        }
    }
}
