import Foundation
import MetalKit
import QuartzCore

enum Poster: String, CaseIterable {
    case gloss, relief, punch
}

struct PointLetter {
    var pose: LetterPose
    var unit: Float
}

struct GlossFrame {
    var letters: [PointLetter] = []
    var sparks: [ClearSpark] = []
}

struct GlyphCatalog: Decodable {
    struct Glyph: Decodable {
        var offset: Int
        var count: Int
        var width: Float
        var slot: Int
    }

    struct Headline: Decodable {
        var letter: String
        var x: Float
        var y: Float
        var sx: Float
        var sy: Float
        var rz: Float
    }

    var glyphs: [String: Glyph]
    var title: [Headline]
}

final class GlossRenderer: NSObject, MTKViewDelegate {
    private struct Uniforms {
        var placement: SIMD4<Float>
        var angles: SIMD4<Float>
        var size: SIMD4<Float>
        var finish: Float
        var accent: Float
    }

    enum SetupError: Error { case device, shader, resource(String) }

    let device: MTLDevice
    private struct Artwork {
        let catalog: GlyphCatalog
        let mesh: MTLBuffer
        let indices: MTLBuffer
        let shadows: MTLTexture?
    }
    private let artwork: [Poster: Artwork]
    var poster = Poster.gloss
    private var active: Artwork { artwork[poster]! }
    var catalog: GlyphCatalog { active.catalog }
    private let queue: MTLCommandQueue
    private let black: MTLTexture
    private let orange: MTLTexture
    private let normals: MTLTexture
    private let glyphPipeline: MTLRenderPipelineState
    private let shadowPipeline: MTLRenderPipelineState
    private let sparkPipeline: MTLRenderPipelineState
    private let glyphDepth: MTLDepthStencilState
    private let shadowDepth: MTLDepthStencilState
    // Shared by the instanced shadow pass and the indexed 3D faces.
    private var uniforms = [Uniforms]()
    private var glyphs = [GlyphCatalog.Glyph]()
    private var lastFrame: CFTimeInterval?
    let samples: Int
    var frame: ((Float, CGSize) -> GlossFrame)?

    init(bundle: Bundle = .main) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw SetupError.device
        }
        self.device = device
        self.queue = queue
        let samples = device.supportsTextureSampleCount(2) ? 2 : 1
        self.samples = samples

        func url(_ file: String, _ ext: String) throws -> URL {
            guard let url = bundle.url(forResource: file, withExtension: ext) else {
                throw SetupError.resource(file)
            }
            return url
        }

        func buffer(_ name: String, _ ext: String) throws -> MTLBuffer {
            let bytes = try Data(contentsOf: url(name, ext))
            guard let result = bytes.withUnsafeBytes({ buffer -> MTLBuffer? in
                guard let address = buffer.baseAddress else { return nil }
                return device.makeBuffer(bytes: address, length: buffer.count)
            }) else { throw SetupError.resource(name + "." + ext) }
            return result
        }

        func matcap(_ name: String) throws -> MTLTexture {
            let data = try Data(contentsOf: url(name, "rgba"))
            let size = 384
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: size,
                                                                       height: size, mipmapped: false)
            guard data.count == size * size * 4, let texture = device.makeTexture(descriptor: descriptor) else {
                throw SetupError.resource(name)
            }
            data.withUnsafeBytes { buffer in
                if let address = buffer.baseAddress {
                    texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0,
                                    withBytes: address, bytesPerRow: size * 4)
                }
            }
            return texture
        }

        black = try matcap("black")
        orange = try matcap("orange")
        let loader = MTKTextureLoader(device: device)
        let options: [MTKTextureLoader.Option: Any] = [.SRGB: false, .origin: MTKTextureLoader.Origin.topLeft]
        normals = try loader.newTexture(URL: url("normals", "png"), options: options)
        var loaded = [Poster: Artwork]()
        for style in Poster.allCases {
            let name = style.rawValue
            let shadow = style == .gloss ? "shadows" : "relief-shadows"
            loaded[style] = try Artwork(
                catalog: JSONDecoder().decode(GlyphCatalog.self, from: Data(contentsOf: url(name, "json"))),
                mesh: buffer(name, "mesh"), indices: buffer(name, "indices"),
                shadows: style == .punch ? nil : loader.newTexture(URL: url(shadow, "png"), options: options))
        }
        artwork = loaded

        guard let library = device.makeDefaultLibrary() else { throw SetupError.shader }
        func pipeline(vertex: String, fragment: String) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.rasterSampleCount = samples
            descriptor.depthAttachmentPixelFormat = .depth32Float
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.sourceAlphaBlendFactor = .one
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }

        glyphPipeline = try pipeline(vertex: "letterVertex", fragment: "lacquerFragment")
        shadowPipeline = try pipeline(vertex: "shadowVertex", fragment: "shadowFragment")
        sparkPipeline = try pipeline(vertex: "sparkVertex", fragment: "sparkFragment")
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .always
        guard let shadowDepth = device.makeDepthStencilState(descriptor: depth) else { throw SetupError.device }
        self.shadowDepth = shadowDepth
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true
        guard let glyphDepth = device.makeDepthStencilState(descriptor: depth) else { throw SetupError.device }
        self.glyphDepth = glyphDepth
        super.init()
    }

    func resetClock() { lastFrame = nil }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    #if DEBUG
    private let traceFrames = ProcessInfo.processInfo.arguments.contains("-traceFrames")
    private var samplesMS = [Double]()
    #endif

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastFrame.map { Float(now - $0) } ?? 0
        #if DEBUG
        if traceFrames && dt > 0 {
            samplesMS.append(Double(dt) * 1000)
            if samplesMS.count == 180 {
                let sorted = samplesMS.sorted()
                NSLog("Dropcase frame callbacks %@ mean %.2f ms p95 %.2f ms", poster.rawValue,
                      samplesMS.reduce(0, +) / 180, sorted[170])
                samplesMS.removeAll(keepingCapacity: true)
            }
        }
        #endif
        lastFrame = now
        let size = view.bounds.size
        guard size.width > 0, size.height > 0,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer(), let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else { return }

        let frame = self.frame?(dt, size) ?? GlossFrame()
        let letters = frame.letters
        let art = active
        uniforms.removeAll(keepingCapacity: true)
        glyphs.removeAll(keepingCapacity: true)
        for letter in letters where letter.pose.scale > 0.001 {
            guard let glyph = art.catalog.glyphs[String(letter.pose.letter)] else { continue }
            glyphs.append(glyph)
            uniforms.append(placement(letter, glyph: glyph, size: size))
        }
        // Metal inline buffer bindings are limited to 4 KiB.
        let stride = MemoryLayout<Uniforms>.stride
        let batch = 4096 / stride
        uniforms.withUnsafeBufferPointer { data in
            guard let base = data.baseAddress else { return }
            if let shadows = art.shadows {
                encoder.setRenderPipelineState(shadowPipeline)
                encoder.setDepthStencilState(shadowDepth)
                encoder.setFragmentTexture(shadows, index: 0)
                for offset in Swift.stride(from: 0, to: data.count, by: batch) {
                    let count = min(batch, data.count - offset)
                    encoder.setVertexBytes(base + offset, length: count * stride, index: 1)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
                }
            }
            encoder.setRenderPipelineState(glyphPipeline)
            encoder.setDepthStencilState(glyphDepth)
            encoder.setVertexBuffer(art.mesh, offset: 0, index: 0)
            encoder.setFragmentTexture(normals, index: 1)
            encoder.setFragmentTexture(black, index: 0)
            var accent = false
            for i in glyphs.indices {
                let local = i % batch
                if local == 0 {
                    encoder.setVertexBytes(base + i, length: min(batch, data.count - i) * stride, index: 1)
                }
                if poster == .gloss && accent != (data[i].accent > 0) {
                    accent.toggle()
                    encoder.setFragmentTexture(accent ? orange : black, index: 0)
                }
                let glyph = glyphs[i]
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: glyph.count, indexType: .uint32,
                    indexBuffer: art.indices, indexBufferOffset: glyph.offset * 4, instanceCount: 1,
                    baseVertex: 0, baseInstance: local)
            }
        }
        if !frame.sparks.isEmpty {
            encoder.setRenderPipelineState(sparkPipeline)
            encoder.setDepthStencilState(shadowDepth)
            var viewport = SIMD2(Float(size.width), Float(size.height))
            encoder.setVertexBytes(&viewport, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            // Keep uploads below Metal's 4 KiB limit for inline vertex data.
            let stride = MemoryLayout<ClearSpark>.stride
            let capacity = 4096 / stride
            frame.sparks.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                for offset in Swift.stride(from: 0, to: buffer.count, by: capacity) {
                    let count = min(capacity, buffer.count - offset)
                    encoder.setVertexBytes(base + offset, length: count * stride, index: 0)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
                }
            }
        }
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }

    private func placement(_ letter: PointLetter, glyph: GlyphCatalog.Glyph, size: CGSize) -> Uniforms {
        let pose = letter.pose
        // 0 = lacquer, 1/2 = relief, 3/4 = punch (regular/active).
        let finish: Float = poster == .gloss ? 0 : (poster == .relief ? 1 : 3) + (pose.orange ? 1 : 0)
        return Uniforms(
            placement: SIMD4(pose.x, pose.y, pose.scale * letter.unit, pose.lift),
            angles: SIMD4(pose.rx + (poster == .gloss ? 0.028 : 0), pose.ry - (poster == .gloss ? 0.035 : 0), -pose.roll, Float(glyph.slot)),
            size: SIMD4(Float(size.width), Float(size.height), pose.sx, pose.sy),
            finish: finish, accent: pose.orange ? 1 : 0
        )
    }
}
