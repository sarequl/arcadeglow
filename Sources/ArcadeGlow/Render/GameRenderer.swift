import MetalKit
import SwiftUI

/// Draws the latest core frame with one of the display filters. The shader is
/// compiled from source at launch so SwiftPM doesn't need a .metallib step.
final class GameRenderer: NSObject, MTKViewDelegate {
    struct Uniforms {
        var scale: SIMD2<Float>
        var sourceSize: SIMD2<Float>
        var outputSize: SIMD2<Float>
        var mode: Int32
        var time: Float
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let linear: MTLSamplerState
    private var texture: MTLTexture?
    private var uploadedGeneration: UInt64 = .max
    private let start = CACurrentMediaTime()

    var frameBuffer: FrameBuffer?
    var filter: DisplayFilter = .crt
    var aspect: Double = 4.0 / 3.0
    var integerScale = false

    init?(view: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let lib = try device.makeLibrary(source: Shaders.source, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "vmain")
            desc.fragmentFunction = lib.makeFunction(name: "fmain")
            desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
            pipeline = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            NSLog("ArcadeGlow shader error: \(error)")
            return nil
        }
        let s = MTLSamplerDescriptor()
        s.minFilter = .linear; s.magFilter = .linear
        s.sAddressMode = .clampToEdge; s.tAddressMode = .clampToEdge
        linear = device.makeSamplerState(descriptor: s)!
        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private func upload() {
        frameBuffer?.withFrame { ptr, w, h, gen in
            guard gen != uploadedGeneration else { return }
            if texture?.width != w || texture?.height != h {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
                d.usage = .shaderRead
                texture = device.makeTexture(descriptor: d)
            }
            texture?.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: ptr, bytesPerRow: w * 4)
            uploadedGeneration = gen
        }
    }

    func draw(in view: MTKView) {
        upload()
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer() else { return }
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].loadAction = .clear
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }

        if let tex = texture {
            let out = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
            let src = SIMD2<Float>(Float(tex.width), Float(tex.height))
            let a = Float(aspect > 0 ? aspect : Double(src.x / src.y))
            var w: Float, h: Float
            if out.x / out.y > a { h = out.y; w = h * a } else { w = out.x; h = w / a }
            // Breathing room so the picture never touches the window's rounded corners;
            // CRT gets a little more for its bezel.
            let margin: Float = filter == .crt ? 0.965 : 0.985
            w *= margin; h *= margin
            if integerScale {
                let k = max(1, floor(h / src.y))
                h = k * src.y; w = h * a
                if w > out.x { w = out.x; h = w / a }
            }
            var u = Uniforms(scale: SIMD2(w / out.x, h / out.y), sourceSize: src, outputSize: SIMD2(w, h),
                             mode: Int32(filter.rawValue), time: Float(CACurrentMediaTime() - start))
            enc.setRenderPipelineState(pipeline)
            enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
            enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
            enc.setFragmentTexture(tex, index: 0)
            enc.setFragmentSamplerState(linear, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

struct GameScreen: NSViewRepresentable {
    let frameBuffer: FrameBuffer
    let filter: DisplayFilter
    let aspect: Double
    let integerScale: Bool

    final class Coordinator { var renderer: GameRenderer? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 120
        view.framebufferOnly = true
        view.layer?.isOpaque = true
        if let r = GameRenderer(view: view) {
            view.device = r.device
            view.delegate = r
            context.coordinator.renderer = r
        }
        update(context.coordinator.renderer)
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) { update(context.coordinator.renderer) }

    private func update(_ r: GameRenderer?) {
        r?.frameBuffer = frameBuffer
        r?.filter = filter
        r?.aspect = aspect
        r?.integerScale = integerScale
    }
}

enum Shaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float2 scale; float2 sourceSize; float2 outputSize; int mode; float time; };
    struct VOut { float4 position [[position]]; float2 uv; };

    vertex VOut vmain(uint vid [[vertex_id]], constant Uniforms& u [[buffer(0)]]) {
        const float2 pos[4] = { float2(-1,-1), float2(1,-1), float2(-1,1), float2(1,1) };
        const float2 uv[4]  = { float2(0,1),   float2(1,1),  float2(0,0),  float2(1,0) };
        VOut o;
        o.position = float4(pos[vid] * u.scale, 0, 1);
        o.uv = uv[vid];
        return o;
    }

    // Sharp bilinear: crisp pixels at any scale without shimmering.
    float3 sharp(texture2d<float> t, sampler s, float2 uv, float2 src, float2 dst) {
        float2 texel = uv * src;
        float2 scale = max(floor(dst / src), 1.0);
        float2 region = 0.5 - 0.5 / scale;
        float2 d = fract(texel) - 0.5;
        float2 f = (d - clamp(d, -region, region)) * scale + 0.5;
        return t.sample(s, (floor(texel) + f) / src).rgb;
    }

    float3 scanlines(texture2d<float> t, sampler s, float2 uv, float2 src, float2 dst) {
        float3 c = sharp(t, s, uv, src, dst);
        float y = fract(uv.y * src.y);
        float beam = mix(0.55, 1.0, pow(sin(y * M_PI_F), 1.6));
        return c * beam * 1.18;
    }

    float3 crt(texture2d<float> t, sampler s, float2 uv, float2 src, float2 dst, float time) {
        // Barrel curvature. The warp only expands (screen -> source), so every source
        // pixel stays on screen; the screen corners fall outside and become bezel.
        const float2 k = float2(0.028, 0.036);
        float2 cc = uv * 2.0 - 1.0;
        cc *= 1.0 + float2(cc.y * cc.y * k.x, cc.x * cc.x * k.y);
        float2 cuv = cc * 0.5 + 0.5;
        if (any(cuv < 0.0) || any(cuv > 1.0)) return float3(0);

        // Soft horizontal beam: blend three taps
        float2 px = float2(1.0 / src.x, 0);
        float3 c = sharp(t, s, cuv, src, dst) * 0.6
                 + t.sample(s, cuv - px * 0.6).rgb * 0.2
                 + t.sample(s, cuv + px * 0.6).rgb * 0.2;

        // Gaussian scanlines; bright pixels bloom wider
        float y = fract(cuv.y * src.y) - 0.5;
        float lum = dot(c, float3(0.299, 0.587, 0.114));
        float width = mix(0.22, 0.42, lum);
        c *= exp(-(y * y) / (2.0 * width * width)) * 1.45;

        // Aperture grille
        int x = int(cuv.x * dst.x) % 3;
        float3 mask = x == 0 ? float3(1.08, 0.86, 0.86) : (x == 1 ? float3(0.86, 1.08, 0.86) : float3(0.86, 0.86, 1.08));
        c *= mask;

        // Glow from a wider blur
        float3 glow = t.sample(s, cuv + float2(2.0, 1.0) / src).rgb + t.sample(s, cuv - float2(2.0, 1.0) / src).rgb;
        c += glow * 0.06;

        // Vignette + rounded corners + faint flicker
        // Gentle vignette: edge rows stay ~85% bright so nothing reads as cut off.
        float2 e = abs(cc);
        c *= 1.0 - 0.15 * pow(max(e.x, e.y), 6.0);
        // Rounded tube corners, anti-aliased against the bezel.
        // Boundary sits one AA width outside the frame, so edge pixels keep full brightness.
        float aa = 3.0 / dst.y;
        float2 q = max(abs(cc) - (1.0 - 0.06), 0.0);
        c *= clamp(-(length(q) - 0.06 - aa) / aa, 0.0, 1.0);
        c *= 0.985 + 0.015 * sin(time * 60.0);
        return c;
    }

    float3 lcd(texture2d<float> t, sampler s, float2 uv, float2 src, float2 dst) {
        float3 c = sharp(t, s, uv, src, dst);
        float2 cell = fract(uv * src);
        float2 px = src / dst;           // size of one output pixel in source cells
        float2 edge = smoothstep(float2(0), px * 1.2, cell) * smoothstep(float2(0), px * 1.2, 1.0 - cell);
        float grid = mix(0.72, 1.0, edge.x * edge.y);
        c = pow(c, float3(1.08)) * grid * 1.1;
        return mix(c, c * float3(1.02, 1.0, 0.96), 0.6); // a touch of warm IPS
    }

    fragment float4 fmain(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]],
                          texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]]) {
        float3 c;
        switch (u.mode) {
            case 1: c = scanlines(tex, smp, in.uv, u.sourceSize, u.outputSize); break;
            case 2: c = crt(tex, smp, in.uv, u.sourceSize, u.outputSize, u.time); break;
            case 3: c = lcd(tex, smp, in.uv, u.sourceSize, u.outputSize); break;
            default: c = sharp(tex, smp, in.uv, u.sourceSize, u.outputSize);
        }
        return float4(saturate(c), 1.0);
    }
    """
}
