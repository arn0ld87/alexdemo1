#import "scene.h"
#include "music.h"
#include <simd/simd.h>

// C23 embeds the source bytes. The executable never opens a shader file.
static const char source[] = {
#embed "scene.metal"
    , 0
};

static id<MTLRenderPipelineState> filter, composite;
static id<MTLTexture> field, glow, scratch;

static id<MTLRenderPipelineState> pass(id<MTLLibrary> lib, NSString *fragment,
                                        MTLPixelFormat format, BOOL particles) {
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.vertexFunction = [lib newFunctionWithName:particles ? @"orbit" : @"screen"];
    d.fragmentFunction = [lib newFunctionWithName:fragment];
    d.colorAttachments[0].pixelFormat = format;
    if (particles) {
        d.colorAttachments[0].blendingEnabled = YES;
        d.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOne;
        d.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
    }
    NSError *error = nil;
    id<MTLRenderPipelineState> state = [lib.device newRenderPipelineStateWithDescriptor:d error:&error];
    if (!state) fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
    return state;
}

id<MTLRenderPipelineState> makePipeline(id<MTLDevice> device) {
    NSError *error = nil;
    id<MTLLibrary> lib = [device newLibraryWithSource:@(source) options:nil error:&error];
    if (!lib) {
        fprintf(stderr, "Metal: %s\n", error.localizedDescription.UTF8String);
        return nil;
    }
    filter = pass(lib, @"blur", MTLPixelFormatRGBA16Float, NO);
    composite = pass(lib, @"finish", MTLPixelFormatBGRA8Unorm, NO);
    return filter && composite ? pass(lib, @"spark", MTLPixelFormatRGBA16Float, YES) : nil;
}

static id<MTLTexture> texture(id<MTLDevice> device, unsigned w, unsigned h) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float width:w height:h mipmapped:NO];
    d.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    d.storageMode = MTLStorageModePrivate;
    return [device newTextureWithDescriptor:d];
}

typedef struct { simd_float4 frame, pulse, axis; } Uniforms;

static void draw(id<MTLCommandBuffer> commands, id<MTLRenderPipelineState> state,
                 id<MTLTexture> target, id<MTLTexture> input, Uniforms u) {
    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    d.colorAttachments[0].texture = target;
    d.colorAttachments[0].loadAction = input ? MTLLoadActionDontCare : MTLLoadActionClear;
    d.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> e = [commands renderCommandEncoderWithDescriptor:d];
    [e setRenderPipelineState:state];
    if (!input) {
        [e setVertexBytes:&u length:sizeof u atIndex:0];
        [e drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:96 * 2048];
    } else {
        [e setFragmentBytes:&u length:sizeof u atIndex:0];
        [e setFragmentTexture:input atIndex:0];
        if (state == composite) [e setFragmentTexture:glow atIndex:1];
        [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    }
    [e endEncoding];
}

void encodeScene(id<MTLCommandBuffer> commands, id<MTLRenderPipelineState> pipeline,
                 id<MTLTexture> target, unsigned sample) {
    float width = target.width, height = target.height;
    float scale = fminf(1, 1200 / height);
    unsigned w = roundf(scale * width), h = roundf(scale * height);
    if (field.width != w || field.height != h) {
        field = texture(target.device, w, h);
        glow = texture(target.device, (w + 3) / 4, (h + 3) / 4);
        scratch = texture(target.device, glow.width, glow.height);
    }
    Uniforms u = { .frame = {w, h, sample / (float)sampleRate, sample / (4.f * stepFrames)} };
    float pulse[4];
    musicPulse(sample, pulse);
    memcpy(&u.pulse, pulse, sizeof pulse);
    draw(commands, pipeline, field, nil, u);
    u.axis.x = 1.f / glow.width;
    draw(commands, filter, scratch, field, u);
    u.axis.x = 0;
    u.axis.y = 1.f / glow.height;
    draw(commands, filter, glow, scratch, u);
    u.axis = (simd_float4){width, height, 0, 0};
    draw(commands, composite, target, field, u);
}
