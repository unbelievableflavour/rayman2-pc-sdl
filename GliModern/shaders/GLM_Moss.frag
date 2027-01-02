/*
 ----------------------------------------------------------------------------------------
  GLM_Moss.frag : a layer of moss: small cushions with a fine down on them. What reaches over the
  layer is drawn; the layers over each other are the soft mass
 ----------------------------------------------------------------------------------------
 */
#version 450
#extension GL_GOOGLE_include_directive : require
#include "GLM_Scene.glsl"
layout(set = 0, binding = 4) uniform sampler2DShadow u_ShadowMap;
layout(push_constant) uniform GLM_tdstMossPush
{
    uint  ulDraw;
    uint  ulLayer;
    uint  ulLights;
    uint  ulGlows;
    uvec4 v_Thing;
} w;
layout(location = 0) in vec3 v_Color;
layout(location = 1) in float v_Fog;
layout(location = 2) flat in vec4 v_FogColor;
layout(location = 3) in vec4 v_Tile;
layout(location = 4) in float v_Dark;
layout(location = 5) in vec3 v_Bark;
layout(location = 6) in float v_Height;
layout(location = 7) in float v_Front;
layout(location = 8) in float v_Wall;
layout(location = 0) out vec4 o_Color;

#define C_xCushion      4.5         /* cushions a unit, or so */
#define C_xDown         75.0        /* and hairs */

float GLM_fn_xHash(ivec3 p)
{
    uint h = uint(p.x) * 0x8DA6B343u ^ uint(p.y) * 0xD8163841u ^ uint(p.z) * 0xCB1AB31Fu;

    h = (h ^ (h >> 15)) * 0x2C1B3C6Du;
    return float((h ^ (h >> 13)) & 0xFFFFu) * (1.0 / 65535.0);
}

/* smooth noise in space, 0 to 1 */
float GLM_fn_xNoise(vec3 p)
{
    ivec3 c = ivec3(floor(p));
    vec3  s = p - vec3(c);

    s *= s * (3.0 - 2.0 * s);
    return mix(mix(mix(GLM_fn_xHash(c), GLM_fn_xHash(c + ivec3(1, 0, 0)), s.x), mix(GLM_fn_xHash(c + ivec3(0, 1, 0)), GLM_fn_xHash(c + ivec3(1, 1, 0)), s.x), s.y),
               mix(mix(GLM_fn_xHash(c + ivec3(0, 0, 1)), GLM_fn_xHash(c + ivec3(1, 0, 1)), s.x), mix(GLM_fn_xHash(c + ivec3(0, 1, 1)), GLM_fn_xHash(c + ivec3(1, 1, 1)), s.x), s.y), s.z);
}

void main()
{
    float xNb = float(w.ulLayer & 0xFFFFu), xLayer = (float(w.ulLayer >> 16) + 0.5) / xNb;
    vec3  stWide = fwidth(v_Bark);
    float xPixel = max(stWide.x, max(stWide.y, stWide.z));

    if ( v_Front <= 0.0 || v_Height <= xLayer * 0.6 )
        discard;

    /* round at a patch's border, which is frayed. What can no more reach the layer is left out before the next noise is worked out */
    float xSoft = 0.5 / xNb, xNeeded = xLayer - xSoft;
    float xHigh = v_Height - 0.06 * (1.0 - v_Height);

    if ( sqrt(clamp(xHigh * 1.15, 0.0, 1.0)) * (1.30 * 1.34) <= xNeeded )
        discard;
    xHigh -= 0.30 * v_Height * GLM_fn_xNoise(v_Bark * 11.0 + 5.0);

    float xDome = sqrt(clamp(xHigh * 1.15, 0.0, 1.0)) * smoothstep(0.0, 0.25, xHigh);
    float xCushion = 0.65 * GLM_fn_xNoise(v_Bark * C_xCushion);

    if ( xDome * (0.35 + 0.95 * (xCushion + 0.35)) * 1.34 <= xNeeded )
        discard;
    xCushion += 0.35 * GLM_fn_xNoise(v_Bark * (2.7 * C_xCushion) + 17.0);
    if ( xDome * (0.35 + 0.95 * xCushion) * 1.34 <= xNeeded )
        discard;

    /* hairs smaller than a pixel would flicker: their mean instead. By a pixel's surface on the bark: seen aslant it is long and narrow, and they stay */
    float xWide = 1.2 * sqrt(length(cross(dFdx(v_Bark), dFdy(v_Bark))));
    float xFine = 1.0 - smoothstep(0.45, 1.1, xWide * C_xDown), xFinest = 1.0 - smoothstep(0.45, 1.1, xWide * (2.3 * C_xDown));
    float xHair = xFine > 0.0 ? GLM_fn_xNoise(v_Bark * C_xDown) : 0.5;

    if ( xFinest > 0.0 )
        xHair = mix(xHair, 0.55 * xHair + 0.45 * GLM_fn_xNoise(v_Bark * (2.3 * C_xDown) + 9.0), xFinest);
    /* noise is mostly near its middle: drawn apart, each hair has an edge */
    xHair = smoothstep(0.22, 0.78, xHair);
    /* farther away tufts of them take their place */
    if ( xFine < 1.0 )
    {
        float xTuft = 1.0 - smoothstep(0.45, 1.1, xWide * (0.4 * C_xDown));

        xTuft = xTuft > 0.0 ? mix(0.5, smoothstep(0.08, 0.92, GLM_fn_xNoise(v_Bark * (0.4 * C_xDown) + 3.0)), xTuft) : 0.5;
        xHair = mix(xTuft, xHair, xFine);
    }

    float xReach = xDome * (0.35 + 0.95 * xCushion) * (0.66 + 0.68 * xHair);
    float xCover = smoothstep(xLayer - 0.5 * xSoft, xLayer + 0.5 * xSoft, xReach);

    /* it runs out at a patch's border, on a wall over a longer way */
    xCover *= smoothstep(0.0, mix(0.22, 0.45, v_Wall), xHigh);
    if ( xCover < 0.02 )
        discard;

    /* deep between the cushions it is dark, on them light */
    /* thin it has no dark under it, which would be a line around each patch */
    float xDeep = mix(0.95, mix(0.45, 0.70, v_Wall), smoothstep(0.05, mix(0.60, 0.75, v_Wall), v_Height));
    vec3  stColor = v_Color * mix(xDeep, 1.08, smoothstep(0.0, 0.85, xLayer)) * mix(0.74 + 0.52 * xCushion, 0.84 + 0.32 * xCushion, v_Wall) * mix(0.66 + 0.68 * xHair, 0.80 + 0.40 * xHair, v_Wall);

    if ( v_Dark > 0.0 && max(abs(v_Tile.x), abs(v_Tile.y)) < v_Tile.w )
    {
        vec3 t = v_Tile.xyz / v_Tile.w;

        stColor *= 1.0 - v_Dark * (1.0 - textureLod(u_ShadowMap, vec3(f.stGrassShadow.v_Atlas.xy + clamp(t.xy, -0.995, 0.995) * f.stGrassShadow.v_Atlas.zw, min(t.z, 1.0)), 0.0));
    }
    o_Color = vec4(mix(v_FogColor.rgb, min(stColor, 1.0), clamp(v_Fog, v_FogColor.a, 1.0)), xCover);
}
