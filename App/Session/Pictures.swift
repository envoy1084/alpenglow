import Foundation
import Metal

/// Saves what the photo camera sees.
extension Director {
    /// Draws the current view once more without the panel and saves it.
    func takePicture(width: Int, height: Int) {
        guard let world, interface.stage == .photo else { return }
        do {
            let device = world.renderer.device
            let spec = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            spec.usage = [.renderTarget, .shaderRead]
            guard let texture = device.makeTexture(descriptor: spec) else {
                throw BuildError.resource("Not enough memory for the picture.")
            }
            let command = try draw(1.0 / 60, to: texture)
            command?.waitUntilCompleted()
            let image = try PictureFile.image(texture)
            let url = try PictureFile.next()
            interface.pictures += 1
            interface.prints.append(PrintPile.Print(interface.pictures, of: image))
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = Result { try PictureFile.write(image, to: url) }
                DispatchQueue.main.async {
                    switch result {
                    case .success: self?.say("Saved in Pictures, Alpenglow")
                    case .failure(let error): self?.say(error.localizedDescription)
                    }
                }
            }
        } catch {
            say("The picture was not saved. \(error.localizedDescription)")
        }
    }
}
