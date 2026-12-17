#include <metal_stdlib>
using namespace metal;

constant float pi = 3.14159265;
constant float tau = 6.28318531;
struct Uniforms {
    float4 frame; // render width, height, seconds, beats
    float4 pulse; // kick, snare, pluck, melody
    float4 axis;
};
struct Point {
    float4 pos [[position]];
    float size [[point_size]];
    float3 light;
};

float hash(uint x) {
    x ^= x >> 16; x *= 0x7feb352du;
    x ^= x >> 15; x *= 0x846ca68bu;
    return float(x ^ (x >> 16)) * 2.3283064e-10;
}
float2 turn(float2 p, float a) {
    return p * cos(a) + float2(-p.y,p.x) * sin(a);
}
float3 circle(float a) { return float3(cos(a),sin(a),0); }

// Hand-drawn stroke paths, parameterized by distance along the word.
float2 lettering(float d) {
    float2 left = float2(-1.04,-.33), apex = float2(-.728,.36);
    if (d < .76) return mix(left,apex,d/.76);
    if (d < 1.52) return mix(apex,float2(-.416,-.33),(d-.76)/.76);
    if (d < 1.94) return float2(-.938+d-1.52,-.112);
    if (d < 2.52) return float2(-.237,.38-(d-1.94));
    if (d < 2.73) return float2(-.103,-.2)+.134*circle(pi+(d-2.52)*7.48).xy;
    if (d < 4.04) return float2(.235,-.092)+.238*circle((d-2.73)*4.202).xy;
    if (d < 4.51) return float2(.001+d-4.04,-.087);
    if (d < 5.15) return mix(float2(.613,.151),float2(1.043,-.33),(d-4.51)/.64);
    return mix(float2(1.043,.151),float2(.613,-.33),(d-5.15)/.64);
}

vertex Point orbit(uint id [[vertex_id]], constant Uniforms& u [[buffer(0)]]) {
    float t = u.frame.z;
    float kick = u.pulse.x, snap = u.pulse.y, twinkle = u.pulse.z, lead = u.pulse.w;
    float aspect = u.frame.x / u.frame.y;
    uint strand = id >> 11;
    float s = float(id & 2047u) / 2048.;
    float h = hash(strand + 908), k = hash(strand + 4322);
    float4 r = float4(hash(id+1), hash(id+209813), hash(id+473186), hash(id+919231));
    float3 dust = 2*r.xyz-1;
    float g = tau * h;
    float a = tau*s + t * (.11 + h*.045);
    float settle = smoothstep(5.5,14.9,t);
    float knot = smoothstep(14.5,19.,t);
    float shell = smoothstep(28.,32.6,t);
    float flare = smoothstep(36.,39.5,t);
    float lock = smoothstep(1.,11.,t);
    bool wire = strand%4u == 0u;
    float scatter = wire ? .003 : .018+.17*pow(r.z,5.);
    float spread = (1.-.94*lock)*.34 + scatter*.55;

    // Streams of turbulent grains slow and wind around the same axis.
    float x = 4.5*s - 2.25;
    float phase = 2.65*x - .8*t + .74*sin(1.7*x + t*.4);
    float3 cloud = float3(x, .22*sin(phase) + .27*sin(x*1.83 + .54*t + g),
                          .73*cos(x*2.7 + g + .27*t));
    cloud.y += .10*cos(6*x + 2*g - t) + .08*sin(t*.4);
    float focus = smoothstep(1.4,6.6,t);
    float fog = wire ? (.005+.19*(1.-focus)) : (spread*.62+.43*pow(r.z,5.));
    cloud += dust * fog * (1.-.52*settle);
    cloud.xy = turn(cloud.xy,.17 + .14*sin(.42*t));
    // A tilted orbital plane folds into a trefoil.
    float b = 2.*a + .22*t;
    float c = 3.*a - .42*t;
    float tube = g + 4.*a + .41*t;
    float radius = .67 + .27*knot*cos(c) + (.045+.13*k)*cos(tube);
    float3 loop = radius*circle(b);
    loop.z = .41*knot*sin(c) + (.06+.15*k)*sin(tube);
    loop.yz = turn(loop.yz, .54*(1.-knot)+.32*sin(.57*t));
    loop.xz = turn(loop.xz,.54*cos(.38*t));
    loop.xy = turn(loop.xy,-.43 + .12*t);
    loop = loop*.79 + scatter*dust;
    float3 p = mix(cloud,loop,settle);

    // The threads turn into the meridians of a spinning shell.
    float3 globe = .74*circle(a);
    globe.yz = turn(globe.yz,g + .22*t);
    globe.xz = turn(globe.xz,t*.31 + .28*sin(g*5.));
    globe *= 1. + .09*sqrt(k)*sin(3.*g-t);
    globe.xy = turn(globe.xy,.44*t);
    globe += scatter*.58*dust;
    p = mix(p, globe, shell);

    // Seven counter-rotating loops unfurl from the spherical cage.
    float shift = .48*sin(t*1.12+g) + .41*sin(t*.82);
    float3 rose = (.48+.095*cos(g+.74*t))*circle(a)
        + (.272+.051*sin(g))*circle(-6.*a+shift)
        + (.076+.028*snap)*circle(8.*a+g);
    rose.z = .24*sin(a*7.+g*.74+t*.7);
    rose.yz = turn(rose.yz,.38*sin(.86*t));
    rose.xy = turn(rose.xy,t*.15+.12*cos(.67*t));
    rose += scatter*.33*dust;
    if (strand >= 76u) {
        rose = (.92+.085*cos(g))*circle(a);
        rose.yz = turn(rose.yz,.26+.85*k);
        rose.xz = turn(rose.xz,.6*sin(.39*t+g));
        rose.xy = turn(rose.xy,.42*t);
    }
    p = mix(p,.92*rose,flare);
    float intake = smoothstep(35.6,37.22,t)*(1.-smoothstep(37.22,37.67,t));
    p *= 1. + .052*kick + .02*lead - .46*intake;

    float dist = 5.79*fract(17.*s + k);
    float delay = .95*r.z + .80*dist/5.79;
    float form = smoothstep(49.2 + delay,52.65 + delay,t);
    float2 word = lettering(dist);
    float scale = min(1.16,aspect*.78) * (1. + .04*sin(t*.58));
    float2 jitter = circle(tau*r.y + t*.38).xy * sqrt(r.x)*.041;
    if (wire) jitter = circle(tau*h + 11.*dist + t*1.7).xy*(.018*k+.012);
    word += jitter + (1.-smoothstep(52.4,54.8,t))*dust.xy*.086;
    float3 target = float3(word*scale,.023*dust.z);
    p.xy = turn(p.xy,form*(1.-form)*3.2);
    p = mix(p,target,form);

    bool air = strand >= 85u;
    if (air) {
        p = dust * float3(2.5,1.56,2.1);
        p.xy = turn(p.xy,.05*t + r.w);
        p.z += .22*sin(g+t*.81);
        float wave = max(0.,t-37.5);
        p.xy *= 1.+.42*exp(-2.*wave)*smoothstep(0.,.26,wave);
    }

    float depth = 3.6/(3.6-p.z);
    float2 xy = p.xy*depth;
    xy.x /= aspect;
    float select = .5 + .5*sin(a*3. + .57*t + h*2.);
    float gold = smoothstep(.44,.67,select*.73 + h*.27);
    float3 ice = mix(float3(.038,.19,.56), float3(.04,.77,1.12),k);
    float3 fire = mix(float3(1.,.148,.018),float3(1.,.62,.21),r.y);
    float3 tint = mix(ice,fire,gold);
    if (!air) {
        float warmth = smoothstep(-.8,.8,word.x+.42*sin(1.25*t+word.y*6.));
        float3 metal = mix(float3(.23,.82,1.),float3(1.,.49,.082),warmth);
        tint = mix(tint,metal,form);
    }
    float glint = pow(.5+.5*cos(t*3.6 + a*10. + g*4.),12.);
    float light = .062 + .47*pow(r.w,6.) + .32*glint*(1.+twinkle);
    if (wire) light += focus * (.30 + .93*glint);
    float runner = fract(3.*s - t*.43 + h);
    if (strand%9u == 0u) light += 3.2*exp(-68.*runner)*(1.+lead);
    if (strand >= 76u) light *= 1.-.70*flare;
    float sweep = exp(-30.*pow(abs(word.x - (t-55.4)*.79),2.));
    float shine = (.134 + .33*pow(r.w,5.) + .21*glint + (wire ? .23 : 0.));
    light = mix(light,shine * (1. + sweep + .41*lead),form);
    if (air) light = .015 + .65*pow(r.w,9.);
    float blur = abs(p.z - .16*sin(t));
    float sharp = .84 + 1.4*r.w*r.w + 2.3*step(.987,r.x);
    float size = sharp + blur*blur*(air ? 3.8 : 1.7);
    float pixel = u.frame.y / 900.;
    float diameter = clamp(pixel*depth*size*2.,1.4,88.);
    float energy = pow(pixel*depth*sharp*2./diameter,2.);
    float brightness = (.43 + .68*smoothstep(0.,6.,t)) * (1.+.25*lead+.36*snap);
    Point out;
    out.pos = float4(xy,0,1);
    out.size = diameter;
    out.light = tint*light*energy*brightness;
    return out;
}

fragment half4 spark(Point p [[stage_in]], float2 uv [[point_coord]]) {
    float2 q = 2.*uv-1.;
    float d = dot(q,q);
    return half4(half3(p.light*max(0.,exp(-5.*d)-.00674)),1.);
}

vertex float4 screen(uint id [[vertex_id]]) {
    return float4(id == 1 ? 3. : -1., id == 2 ? 3. : -1.,0,1);
}
constexpr sampler lin(coord::normalized, address::clamp_to_edge, filter::linear);
fragment half4 blur(float4 p [[position]], texture2d<half> src [[texture(0)]],
                    constant Uniforms& u [[buffer(0)]]) {
    float2 uv = p.xy / ceil(u.frame.xy * .25);
    half3 c = 0;
    for (int j = -5; j <= 5; ++j) {
        float2 offset = float(j)*u.axis.xy;
        c += src.sample(lin,uv+offset).rgb * half(.171*exp(-.086*j*j));
    }
    return half4(c,1);
}
fragment half4 finish(float4 p [[position]], texture2d<half> marks [[texture(0)]],
                      texture2d<half> haze [[texture(1)]], constant Uniforms& u [[buffer(0)]]) {
    float2 uv = p.xy / u.axis.xy;
    float2 q = (2.*p.xy-u.axis.xy)/u.axis.y;
    float t = u.frame.z;
    float3 raw = float3(marks.sample(lin,uv).rgb);
    float3 glow = float3(haze.sample(lin,uv).rgb);
    float3 far = 0;
    for (int i=0; i<8; ++i) {
        float2 d = circle(i*2.4).xy*(.009+.003*i);
        far += float3(haze.sample(lin,uv+d).rgb)*.125;
    }
    float3 color = raw*.83 + glow*.54 + far*.32;
    float2 light = turn(q,.24*sin(t*.4));
    float sky = exp(-1.6*dot(light*float2(.7,1.4),light*float2(.7,1.4)));
    color += mix(float3(.001,.014,.042),float3(.025,.006,.012),
                 smoothstep(-.4,.8,light.x))*sky;
    // Let the first downbeat after the break travel out across the field.
    float dt = max(0.,t-37.5);
    float shell = exp(-24.*abs(length(q)-(.38+1.54*dt)));
    color += float3(.13,.41,.69)*shell*exp(-2.9*dt)*smoothstep(0.,.055,dt);
    color *= 1. / (1. + .34*dot(q,q));
    float3 rgb = pow(1.-exp(-color),float3(.56));
    float grain = hash(uint(p.x)+uint(p.y)*7139u+uint(t*24)*3553u)-.5;
    float fade = smoothstep(0.,1.6,t)*(1.-smoothstep(57.9,60.,t));
    return half4(half3((rgb+grain*.021)*fade),1);
}
