#pragma once
#import <Metal/Metal.h>

id<MTLRenderPipelineState> makePipeline(id<MTLDevice> device);
void encodeScene(id<MTLCommandBuffer> commands, id<MTLRenderPipelineState> pipeline,
                 id<MTLTexture> target, unsigned sample);
