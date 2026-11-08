package org.telegram.ox.ui.shell;

/** Screen-space lens over a known backdrop plane; this is not a full-scene/hardware ray tracer. */
final class OxOptics {
    private OxOptics() { }
    static final String GEOMETRY=
        "uniform shader image; uniform float2 origin; uniform float2 size;"
        +"uniform float radius; uniform float edge; uniform float strength;"
        +"float sdf(float2 p){float2 q=abs(p-size*.5)-(size*.5-float2(radius));"
        +"return length(max(q,float2(0)))+min(max(q.x,q.y),0.0)-radius;}"
        +"float2 normal2(float2 p){float2 n=float2(sdf(p+float2(.5,0))-sdf(p-float2(.5,0)),"
        +"sdf(p+float2(0,.5))-sdf(p-float2(0,.5)));return n/max(length(n),.001);}"
        +"float lens(float2 p){float t=clamp(-sdf(p)/max(edge,2.0),0.0,1.0);"
        +"return sqrt(max(0.0,1.0-(1.0-t)*(1.0-t)))*max(strength,1.0);}";
    static final String REFRACTION=GEOMETRY
        +"uniform float trace;"
        +"half4 main(float2 p){float2 l=p-origin;float d=sdf(l);float2 g=normal2(l);"
        +"float t=clamp(-d/max(edge,2.0),0.0,1.0);float f=pow(max(0.0,1.0-t),2.2);"
        +"float2 uv=p-g*strength*f;"
        +"if(trace>.5&&d<0.0&&t<.999){"
        +"float h=lens(l);float2 dh=float2(lens(l+float2(.5,0))-lens(l-float2(.5,0)),"
        +"lens(l+float2(0,.5))-lens(l-float2(0,.5)));"
        +"float3 n=normalize(float3(-dh,1.0));float eta=.69;float k=1.0-eta*eta*(1.0-n.z*n.z);"
        +"float3 ray=eta*float3(0,0,-1)+(eta*n.z-sqrt(max(k,0.0)))*n;"
        +"float3 at=float3(l,h);float3 previous=at;float stepLength=max(strength,1.0)*.24;"
        +"for(int i=0;i<8;i++){previous=at;at+=ray*stepLength;if(at.z<=-.22*lens(at.xy))break;}"
        +"for(int j=0;j<4;j++){float3 mid=(previous+at)*.5;"
        +"if(mid.z>-.22*lens(mid.xy))previous=mid;else at=mid;}"
        +"float2 hit=at.xy+ray.xy*max(0.0,(at.z+max(strength,1.0)*1.8)/max(-ray.z,.1));"
        +"uv=origin+hit;}"
        // Keep one child evaluation outside branches; verified against an opaque blur probe.
        +"return image.eval(clamp(uv,float2(0),size+origin*2.0-float2(1)));}";
    static final String LIGHTING=GEOMETRY
        +"uniform float2 light; uniform float press; uniform float inkLuma; uniform float dark;"
        +"float3 lin(float3 c){return mix(c/12.92,pow((c+.055)/1.055,float3(2.4)),step(float3(.04045),c));}"
        +"float3 srgb(float3 c){return mix(c*12.92,1.055*pow(max(c,float3(0)),float3(.4166667))-.055,step(float3(.0031308),c));}"
        +"half4 main(float2 p){float2 l=p-origin;half4 base=image.eval(p);float d=sdf(l);"
        +"float t=clamp(-d/max(edge,2.0),0.0,1.0);float rim=pow(1.0-t,2.0);"
        +"float2 g=normal2(l);float side=clamp(rim*.88,0.0,.96);"
        +"float3 n=normalize(float3(g*side,sqrt(max(.02,1.0-side*side))));"
        +"half3 envA=image.eval(origin+size*.25).rgb;half3 envB=image.eval(origin+size*.75).rgb;"
        +"float gradient=dot(float3(envB-envA),float3(.2126,.7152,.0722));float2 environment=float2(gradient*.707);"
        +"float3 L=normalize(float3(light+environment*.4,1.1));float3 H=normalize(L+float3(0,0,1));"
        +"float fresnel=.04+.96*pow(1.0-n.z,5.0);"
        +"float spec=pow(max(dot(n,H),0.0),38.0)*rim;"
        +"half3 ambient=(envA+envB)*.5;"
        +"half3 reflected=mix(ambient,half3(1),.48);"
        +"float energy=(fresnel*.18+spec*.17+press*.045*rim);"
        +"float3 rgb=lin(clamp(float3(base.rgb*(1.0-energy*.3)+reflected*energy),0.0,1.0));"
        +"float lum=dot(rgb,float3(.2126,.7152,.0722));"
        +"if(dark>.5){float maximum=max(.008,(inkLuma+.05)/4.5-.05)*.8;rgb*=min(1.0,maximum/max(lum,.001));}"
        +"else{float minimum=min(.95,4.5*(inkLuma+.05)-.05);if(lum<minimum)rgb=mix(rgb,float3(1),(minimum-lum)/max(1.0-lum,.001));}"
        +"return half4(srgb(rgb),base.a);}";
}
