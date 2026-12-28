// Run from ios with "swift Tools/icons.swift" on a Metal-capable Mac.
// Render the same indexed meshes, shadows and lacquer as the playing field.
import MetalKit
import AppKit
import UniformTypeIdentifiers

let gpu = MTLCreateSystemDefaultDevice()!
let queue = gpu.makeCommandQueue()!
let library = try gpu.makeLibrary(source: String(contentsOfFile:"Sources/Gloss.metal", encoding:.utf8), options:nil)
let size = 2048
func file(_ path: String) -> URL { URL(fileURLWithPath: path) }
func folder(_ path: String) throws { try FileManager.default.createDirectory(atPath:path, withIntermediateDirectories:true) }
func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = library.makeFunction(name:vertex)
    d.fragmentFunction = library.makeFunction(name:fragment)
    d.depthAttachmentPixelFormat = .depth32Float
    let c = d.colorAttachments[0]!
    c.pixelFormat = .rgba8Unorm
    c.isBlendingEnabled = true
    c.sourceRGBBlendFactor = .one
    c.sourceAlphaBlendFactor = .one
    c.destinationRGBBlendFactor = .oneMinusSourceAlpha
    c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    return try gpu.makeRenderPipelineState(descriptor:d)
}
let glyphs = try pipeline("letterVertex","lacquerFragment")
let shadows = try pipeline("shadowVertex","shadowFragment")
func image(_ name:String) throws -> MTLTexture {
    try MTKTextureLoader(device:gpu).newTexture(URL:file("Resources/"+name+".png"),options:[.SRGB:false])
}
func buffer(_ name:String) throws -> MTLBuffer {
    try Data(contentsOf:file("Resources/"+name)).withUnsafeBytes { gpu.makeBuffer(bytes:$0.baseAddress!,length:$0.count)! }
}
func matcap(_ name:String) throws -> MTLTexture {
    let tex = gpu.makeTexture(descriptor:.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:384,height:384,mipmapped:false))!
    try Data(contentsOf:file("Resources/"+name+".rgba")).withUnsafeBytes {
        tex.replace(region:MTLRegionMake2D(0,0,384,384),mipmapLevel:0,withBytes:$0.baseAddress!,bytesPerRow:1536)
    }
    return tex
}
let caps = try [matcap("black"),matcap("orange")]
let normal = try image("normals")
let depth = MTLDepthStencilDescriptor()
depth.depthCompareFunction = .lessEqual
depth.isDepthWriteEnabled = true
let depthState = gpu.makeDepthStencilState(descriptor:depth)!
let space = CGColorSpace(name:CGColorSpace.sRGB)!
let res = "../android/app/src/main/res"
try folder(res+"/drawable-nodpi")
try folder(res+"/mipmap-anydpi-v26")
struct Catalog: Decodable {
    struct Glyph: Decodable { let offset, count, slot: Int }
    let glyphs:[String:Glyph]
}
func render(_ style:String, _ poses:[SIMD4<Float>]) throws -> CGImage {
    let mesh = try buffer(style+".mesh"), indices = try buffer(style+".indices")
    let catalog = try JSONDecoder().decode(Catalog.self,from:Data(contentsOf:file("Resources/"+style+".json")))
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:size,height:size,mipmapped:false)
    d.usage = .renderTarget
    d.storageMode = .shared
    let target = gpu.makeTexture(descriptor:d)!
    d.pixelFormat = .depth32Float
    d.storageMode = .private
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0)
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = gpu.makeTexture(descriptor:d)
    pass.depthAttachment.loadAction = .clear
    let command = queue.makeCommandBuffer()!
    let encoder = command.makeRenderCommandEncoder(descriptor:pass)!
    let letters = ["D","C"].map { catalog.glyphs[$0]! }
    let gloss = style == "gloss"
    let uniforms = letters.enumerated().flatMap { i,g -> [SIMD4<Float>] in
        let p = poses[i]
        let finish:Float = gloss ? 0 : (style == "relief" ? Float(1+i) : 3)
        return [SIMD4(p.x,p.y,p.z,0),SIMD4(gloss ? 0.09 : 0,gloss ? -0.055 : 0,p.w,Float(g.slot)),
                SIMD4(1024,1024,1,gloss ? 1.12 : 1), SIMD4(finish,0,0,0)]
    }
    uniforms.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!,length:$0.count,index:1) }
    if style != "punch" {
        let shadow = try image(gloss ? "shadows" : "relief-shadows")
        encoder.setRenderPipelineState(shadows)
        encoder.setFragmentTexture(shadow,index:0)
        encoder.drawPrimitives(type:.triangleStrip,vertexStart:0,vertexCount:4,instanceCount:2)
    }
    encoder.setRenderPipelineState(glyphs)
    encoder.setDepthStencilState(depthState)
    encoder.setVertexBuffer(mesh,offset:0,index:0)
    encoder.setFragmentTexture(normal,index:1)
    for (i,g) in letters.enumerated() {
        encoder.setFragmentTexture(caps[i],index:0)
        encoder.drawIndexedPrimitives(type:.triangle,indexCount:g.count,indexType:.uint32,indexBuffer:indices,
            indexBufferOffset:4*g.offset,instanceCount:1,baseVertex:0,baseInstance:i)
    }
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()
    precondition(command.status == .completed)
    var pixels = Data(count:size*size*4)
    pixels.withUnsafeMutableBytes { target.getBytes($0.baseAddress!,bytesPerRow:size*4,from:MTLRegionMake2D(0,0,size,size),mipmapLevel:0) }
    return CGImage(width:size,height:size,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:size*4,space:space,
        bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),
        provider:CGDataProvider(data:pixels as CFData)!,decode:nil,shouldInterpolate:true,intent:.defaultIntent)!
}
func save(_ art:CGImage,_ path:String,_ n:Int, paper:Int? = nil, scale:CGFloat = 1) {
    let alpha:CGImageAlphaInfo = paper == nil ? .premultipliedLast : .noneSkipLast
    let c = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:alpha.rawValue)!
    let rect = CGRect(x:0,y:0,width:n,height:n)
    if let p = paper {
        c.setFillColor(red:CGFloat(p>>16)/255,green:CGFloat(p>>8&255)/255,blue:CGFloat(p&255)/255,alpha:1)
        c.fill(rect)
    }
    let inset = CGFloat(n)*(1-scale)/2
    c.interpolationQuality = .high
    c.draw(art,in:rect.insetBy(dx:inset,dy:inset))
    let dest = CGImageDestinationCreateWithURL(file(path) as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(dest,c.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
}
func icon(_ style:String,_ name:String,_ paper:Int,_ poses:[SIMD4<Float>]) throws {
    let art = try render(style,poses)
    let path = "Sources/Assets.xcassets/"+name+".appiconset"
    try folder(path)
    save(art,path+"/dropcase.png",1024,paper:paper)
    if name != "AppIcon" {
        let metadata = try Data(contentsOf:file("Sources/Assets.xcassets/AppIcon.appiconset/Contents.json"))
        try metadata.write(to:file(path+"/Contents.json"))
    }
    let id = "dc_"+style
    let preview = "Sources/Assets.xcassets/"+id+".imageset"
    try folder(preview)
    save(art,preview+"/preview.png",120,paper:paper)
    try """
    {"images":[{"filename":"preview.png","idiom":"universal","scale":"3x"}],"info":{"author":"xcode","version":1}}

    """.write(toFile:preview+"/Contents.json",atomically:true,encoding:.utf8)
    save(art,res+"/drawable-nodpi/"+id+"_preview.png",144,paper:paper)
    save(art,res+"/drawable-nodpi/"+id+".png",864,scale:0.63)
    try """
    <resources><color name="\(id)_paper">#\(String(format:"%06x",paper))</color></resources>

    """.write(toFile:res+"/values/"+id+".xml",atomically:true,encoding:.utf8)
    let xml = """
    <adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
        <background android:drawable="@color/\(id)_paper" />
        <foreground android:drawable="@drawable/\(id)" />
    </adaptive-icon>
    """
    try (xml+"\n").write(toFile:res+"/mipmap-anydpi-v26/"+id+".xml",atomically:true,encoding:.utf8)
}
try icon("gloss","AppIcon",0xf5f0e5,[SIMD4(298,478,542,0.105),SIMD4(727,485,542,-0.11)])
try icon("relief","Relief",0xe5e9ed,[SIMD4(320,487,685,0),SIMD4(732,487,685,0)])
try icon("punch","Punch",0xec4d32,[SIMD4(335,490,554,0),SIMD4(748,490,554,0)])
