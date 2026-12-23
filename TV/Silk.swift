import SwiftUI
import MetalKit

// Motion stays continuous across artwork, clock and song changes. Only the
// velocity and lighting targets change, so a late cover never resets a wave.
struct Silk: UIViewRepresentable {
    var tint: SIMD3<Float>
    var intensity: Float
    var playing: Bool
    var phrase: String?
    var position: Double?
    var spectrum: [Int]?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.scenePhase) var scene

    func makeCoordinator() -> Loom { Loom() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.isUserInteractionEnabled = false
        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: 1920, height: 1080)
        context.coordinator.prepare(view)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        let loom = context.coordinator
        view.preferredFramesPerSecond = playing ? 30 : 24
        view.isPaused = reduceMotion || scene != .active
        loom.update(self)
        if reduceMotion { view.draw() }
    }

    final class Loom: NSObject, MTKViewDelegate {
        private var queue: MTLCommandQueue?
        private var pipeline: MTLRenderPipelineState?
        private var last: CFTimeInterval?
        private var phase: Double = 1.2
        private var color = SIMD4<Float>(repeating: 0)
        private var target = SIMD4<Float>(repeating: 0)
        private var speed: Float = 0
        private var accent: Float = 0
        private var strength: Float = 0
        private var height: Float = 0
        private var moving = false
        private var phrase: String?
        private var lastPhrase: CFTimeInterval?
        private var cadence: Float = 0.5
        private var spectrum: [Int]?
        private var sampleTime: CFTimeInterval = 0
        private var position: Double?

        func update(_ input: Silk) {
            let now = CACurrentMediaTime()
            moving = input.playing
            target = SIMD4(input.tint, input.intensity)
            if last == nil || input.reduceMotion { color = target }
            if !moving {
                lastPhrase = nil
                cadence = 0.5
            } else if input.phrase != phrase, input.phrase != nil {
                if let start = lastPhrase, (1...9).contains(now - start) {
                    cadence = 0.6 * cadence + 0.4 * Float(1 - (now - start) / 10)
                }
                lastPhrase = now
                accent = 1
            }
            phrase = input.phrase
            spectrum = input.spectrum
            if input.position != position || (input.spectrum != nil && now - sampleTime > 2) {
                position = input.position
                sampleTime = now
            }
        }

        func prepare(_ view: MTKView) {
            guard let device = view.device else { return }
            do {
                let library = try device.makeLibrary(source: Self.source, options: nil)
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "plane")
                descriptor.fragmentFunction = library.makeFunction(name: "silk")
                descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
                pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
                queue = device.makeCommandQueue()
            } catch { print("光影渲染初始化失败", error) }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let pipeline, let buffer = queue?.makeCommandBuffer(),
                  let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
                  let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            let now = CACurrentMediaTime()
            let dt = Float(min(0.1, now - (last ?? now)))
            last = now
            let ease = 1 - exp(-dt * 1.8)
            color += (target - color) * ease
            accent *= exp(-dt * 1.6)
            var energy = 0.22 + 0.34 * cadence + 0.44 * accent
            var pitch: Float = 0.5
            // Local analyses contain ten packed energy / dominant-frequency samples per second.
            if let spectrum, let position {
                let i = Int(min(now - sampleTime, 1.8) * 10) + Int(position * 10) % 10
                if spectrum.indices.contains(i) {
                    energy = 0.84 * Float(spectrum[i] >> 8) / 255 + 0.16 * accent
                    pitch = Float(spectrum[i] & 255) / 255
                }
            }
            strength += ((moving ? energy : 0) - strength) * (1 - exp(-dt * 6))
            height += (pitch - 0.5 - height) * (1 - exp(-dt * 3))
            speed += ((moving ? 0.48 + strength * 0.93 : 0.21) - speed) * ease
            if !view.isPaused { phase += Double(dt * speed) }
            let params = [color, SIMD4<Float>(Float(phase), strength, height, speed)]
            encoder.setRenderPipelineState(pipeline)
            params.withUnsafeBytes { bytes in
                if let start = bytes.baseAddress { encoder.setFragmentBytes(start, length: bytes.count, index: 0) }
            }
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            buffer.present(drawable)
            buffer.commit()
        }

        // Evaluate a folded translucent surface between two drifting curves.
        // Fine caustics hug its edges, with a soft bloom where the folds cross.
        private static let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct V { float4 pos [[position]]; float2 uv; };
        vertex V plane(uint id [[vertex_id]]) {
            float2 p = float2((id << 1) & 2, id & 2);
            return {float4(p*float2(2,-2)+float2(-1,1),0,1),p};
        }
        float bell(float d) { return exp2(-d*d); }
        float hash(float2 p) {
            float3 q = fract(p.xyx * float3(.1031, .11369, .13787));
            q += dot(q, q.yzx + 19.19);
            return fract((q.x + q.y)*q.z);
        }
        float fold(float y, float a, float b, float x, float t) {
            float width = abs(a-b);
            float u = (y-a) / copysign(width+.0001, b-a);
            float inside = smoothstep(-.07,.09,u)*(1.-smoothstep(.8,1.07,u));
            float d = abs(y-a);
            float light = .12 + .88 * powr(.5+.5*cos(12.*x-t*1.26), 3.);
            float weave = .85+.09*sin(41.*u+9.*x-t)+.06*cos(83.*u-16.*x+t*.9);
            float fabric = inside * (.16 + .46*exp2(-4.*abs(u))) * weave;
            float rim = .62*exp2(-d*640.) + .31*exp2(-d*116.) + .18*exp2(-d*28.);
            float caustic = 1. + 1.1*exp2(-width*39.);
            return (fabric + rim) * light * caustic + .10*bell((y-a)*9.);
        }
        fragment half4 silk(V v [[stage_in]], constant float4 *data [[buffer(0)]]) {
            float2 p = v.uv;
            float x = p.x, y = p.y;
            float t = data[1].x, e = data[1].y, pitch = data[1].z;
            float spine = .789 - .235*powr(x,3.) + .064*sin(4.9*x-.52*t-.9)
                        + .029*cos(7.*x+.34*t) - .084*pitch;
            float song = smoothstep(.22,.54,data[1].w);
            // Keep the left fold near the cover and let the right side flow freely.
            spine -= song * .082*bell((x-.16)*5.);
            float spread = 1.+e*.40;
            float a = spine + spread*(.054*sin(6.1*x-.83*t)+.021*cos(11.*x+.31*t));
            float b = spine - spread*(.066*sin(7.*x+.45*t+.35)+.024*cos(8.*x-.3*t));
            float c = spine + spread*(.085*cos(5.5*x-.51*t+.4)+.015*sin(14.*x-.46*t));
            float d = spine + .142*cos(4.*x+.28*t+.7) - .024;
            a += .009*sin(18.*x+1.8*sin(5.*x-.4*t)-.93*t);
            c += .008*sin(22.*x-.32*t);
            float s = fold(y,a,b,x,t)*.83 + fold(y,b,c,x+.26,t*.8)*.38
                    + fold(y,c,a,x+.41,t*.72)*.51 + fold(y,d,b,x+.14,t*.64)*.14;
            float glint = bell((y-a)*66.)*bell(sin(x*5.6-t*.55)*4.);
            s += (.18+e*.21)*glint;
            // Sparse airborne motes drift on independent paths.
            float2 grid = p*float2(29.,16.) - t*float2(.44,-.16);
            float2 cell = floor(grid);
            float n = hash(cell);
            float2 loc = .5 + .35*sin(float2(32.*n+t*.63,73.*n+t*.35));
            float sparkle = bell(length(fract(grid)-loc)*(25.+32.*n));
            s += .54*sparkle*smoothstep(.66,1.,n)*bell((y-spine)*4.)*(.5+.5*cos(n*90.+t));
            float controls = smoothstep(.01,.10,x)*(1.-smoothstep(.40,.47,x))
                           * smoothstep(.69,.77,y)*(1.-smoothstep(.90,.99,y));
            s *= (1.-.92*song*controls) * data[0].w*(.82+.36*e);
            // Wind carries soft motes below the branches. Taper near the clock.
            if (song < 1. && data[0].w > .4) {
                float2 tile = p*float2(6.,4.) - t*float2(.26, .41);
                float seed = hash(floor(tile));
                float2 r = fract(tile)-.5-.31*sin(float2(39.*seed+t*1.35,64.*seed+t*.48));
                float angle = 18.*seed+t*1.6;
                float2 axis = float2(cos(angle),sin(angle));
                float2 leaf = float2(dot(axis,r),dot(float2(-axis.y,axis.x),r));
                leaf.y += leaf.x*leaf.x*4.;
                float far = bell(length(leaf*float2(32.,68.)));
                float near = bell(length(leaf*float2(13.,27.)));
                float petal = mix(.49*far, .24*near, smoothstep(.7,.95,seed));
                float edge = smoothstep(.15,.34,abs(p.x-.5));
                s += (1.-song)*petal*edge*smoothstep(.46,.65,seed);
                float glow = bell((p.y+.65*p.x-.78+.06*cos(t*.56))*4.);
                s += (1.-song)*.045*glow*edge*(.6+.4*sin(t*.86));
            }
            float3 rgb = mix(data[0].rgb, float3(1.), min(.8,s*.59))*s;
            return half4(half3(rgb), half(min(.90, s*.47)));
        }
        """
    }
}
