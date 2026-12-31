import MetalKit
import SwiftUI

struct MobileRow: Encodable {
    let id: String
    let title: String
    let kind: Int
}

struct MobileSnapshot: Encodable {
    var home = false
    var title = ""
    var selected = ""
    var active = ""
    var channels: [MobileRow] = []
    var background: UInt32 = 0
    var foreground: UInt32 = 0
    var muted: UInt32 = 0
}

struct RustSurface: UIViewRepresentable {
    let snapshot: MobileSnapshot
    let action: (String) -> Void

    func makeUIView(context: Context) -> MobileCanvas {
        MobileCanvas(frame: .zero, device: MTLCreateSystemDefaultDevice())
    }

    func updateUIView(_ canvas: MobileCanvas, context: Context) {
        canvas.action = action
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        canvas.pending = String(decoding: data, as: UTF8.self)
        canvas.setNeedsDisplay()
    }
}

// The C callbacks run synchronously inside draw on UIKit's main thread.
// Metal retains each submitted buffer until its command finishes.
final class MobileCanvas: MTKView {
    private let ui = hc_ui_new()
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var atlas: MTLTexture?
    private func texture(_ image: UIImage?) -> MTLTexture? {
        guard let cg = image?.cgImage, let device else { return nil }
        return try? MTKTextureLoader(device: device).newTexture(cgImage: cg, options: [.SRGB: false])
    }
    private lazy var welcome = texture(UIImage(named: "WelcomeArt"))
    private lazy var mark = texture(Bundle.main.path(forResource: "hompcord", ofType: "png").flatMap { UIImage(contentsOfFile: $0) })
    private var encoder: MTLRenderCommandEncoder?
    private var previous: MTLCommandBuffer?
    var pending: String?
    var action: ((String) -> Void)?

    override init(frame: CGRect, device: MTLDevice?) {
        super.init(frame: frame, device: device)
        isPaused = true
        enableSetNeedsDisplay = true
        clearColor = MTLClearColorMake(0.075,0.078,0.118,1)
        guard let device, let library = device.makeDefaultLibrary() else { return }
        queue = device.makeCommandQueue()
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "mobile_vertex")
        d.fragmentFunction = library.makeFunction(name: "mobile_fragment")
        let color = d.colorAttachments[0]!
        color.pixelFormat = colorPixelFormat
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try? device.makeRenderPipelineState(descriptor: d)
    }
    required init(coder: NSCoder) { fatalError("No storyboard") }
    deinit { hc_ui_free(ui) }

    private func event(_ touches: Set<UITouch>, _ phase: Int32) {
        guard let point = touches.first?.location(in: self) else { return }
        hc_ui_input(ui,phase,Float(point.x),Float(point.y))
        setNeedsDisplay()
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { self.event(touches,0) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { self.event(touches,1) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { self.event(touches,2) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { self.event(touches,3) }

    override func draw(_ rect: CGRect) {
        guard bounds.width > 0, bounds.height > 0, let pipeline, let pass = currentRenderPassDescriptor,
              let drawable = currentDrawable, let command = queue?.makeCommandBuffer(),
              let enc = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder = enc
        enc.setRenderPipelineState(pipeline)
        var size = SIMD2<Float>(Float(bounds.width),Float(bounds.height))
        enc.setVertexBytes(&size,length:8,index:1)
        let scale = Float(drawableSize.width / bounds.width)
        let handle = Unmanaged.passUnretained(self).toOpaque()
        let result = hc_ui_render(ui,pending,size.x,size.y,scale,CACurrentMediaTime(),handle,
            { raw,x,y,w,h,full,bytes in
                guard let raw, let bytes else { return }
                let canvas = Unmanaged<MobileCanvas>.fromOpaque(raw).takeUnretainedValue()
                canvas.previous?.waitUntilCompleted()
                if full {
                    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba8Unorm,width:Int(w),height:Int(h),mipmapped:false)
                    canvas.atlas = canvas.device?.makeTexture(descriptor:d)
                }
                canvas.atlas?.replace(region:MTLRegionMake2D(Int(x),Int(y),Int(w),Int(h)),mipmapLevel:0,withBytes:bytes,bytesPerRow:Int(w)*4)
            }, { raw,textureID,vertices,n,indices,count,x,y,right,bottom in
                guard let raw, let vertices, let indices else { return }
                let canvas = Unmanaged<MobileCanvas>.fromOpaque(raw).takeUnretainedValue()
                let image = textureID == 1 ? canvas.welcome : (textureID == 2 ? canvas.mark : canvas.atlas)
                guard let enc = canvas.encoder, let atlas = image,
                      let vb = canvas.device?.makeBuffer(bytes:vertices,length:Int(n)*32,options:[]),
                      let ib = canvas.device?.makeBuffer(bytes:indices,length:Int(count)*4,options:[]) else { return }
                let s = Float(canvas.drawableSize.width / canvas.bounds.width)
                let left = max(0,Int(x*s)), top = max(0,Int(y*s))
                let width = min(Int(canvas.drawableSize.width),Int(ceil(right*s))) - left
                let height = min(Int(canvas.drawableSize.height),Int(ceil(bottom*s))) - top
                guard width > 0, height > 0 else { return }
                enc.setScissorRect(MTLScissorRect(x:left,y:top,width:width,height:height))
                enc.setVertexBuffer(vb,offset:0,index:0)
                enc.setFragmentTexture(atlas,index:0)
                enc.drawIndexedPrimitives(type:.triangle,indexCount:Int(count),indexType:.uint32,indexBuffer:ib,indexBufferOffset:0)
            })
        pending = nil
        encoder = nil
        enc.endEncoding()
        command.present(drawable)
        command.commit()
        previous = command
        if let result, result.pointee != 0 {
            let value = String(cString:result)
            DispatchQueue.main.async { [weak self] in self?.action?(value) }
        }
    }
}
