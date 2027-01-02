/*
 ----------------------------------------------------------------------------------------
  GLM_Ivy.frag : an ivy leaf: five lobes round its stalk's end, a vein in each. The corners
  GLM_Grass.vert makes only hold it, the shape is cut out here
 ----------------------------------------------------------------------------------------
 */
#version 450
#extension GL_GOOGLE_include_directive : require
#include "GLM_Scene.glsl"
layout(set = 0, binding = 4) uniform sampler2DShadow u_ShadowMap;
layout(location = 0) in vec3 v_Color;
layout(location = 1) in float v_Fog;
layout(location = 2) flat in vec4 v_FogColor;
layout(location = 3) flat in vec4 v_Tile;
layout(location = 4) flat in float v_Dark;
layout(location = 5) in vec2 v_Leaf;        /* its stalk is at 0, 0, its tip at 0, 1 */
layout(location = 0) out vec4 o_Color;

#define C_xVein         0.011       /* half of one, at its thick end */

/* the tip's lobe, one at the side and one beside the stalk; the other two are their mirror image. Which way, how long, how wide */
const vec4 a3_v_Lobe[3] = vec4[3]( vec4(0.0, 1.0, 0.82, 0.25), vec4(0.84, 0.54, 0.56, 0.19), vec4(0.88, -0.47, 0.37, 0.17) );

void main()
{
    vec2  p = vec2(abs(v_Leaf.x), v_Leaf.y - 0.18);
    vec2  stWide = fwidth(v_Leaf);
    float xPixel = max(max(stWide.x, stWide.y), 1e-4), xEdge = 1.0, xVein = 0.0;

    for ( int i = 0 ; i < 3 ; i++ )
    {
        vec4  l = a3_v_Lobe[i];
        float xAlong = dot(p, l.xy), xAcross = abs(p.x * l.y - p.y * l.x), xPart = clamp(xAlong / l.z, 0.0, 1.0);
        /* widest at a third, pointed at its end */
        float xHalf = l.w * (1.0 - xPart) * (0.75 + 1.5 * xPart);
        float xOut = max((xAcross - xHalf) * 0.85, max(-xAlong - 0.10, xAlong - l.z));

        xEdge = min(xEdge, xOut);
        if ( xAlong > 0.0 )
        {
            float xThin = C_xVein * (1.0 - 0.7 * xPart);

            xVein = max(xVein, 1.0 - smoothstep(xThin, xThin + max(0.012, xPixel), xAcross));
            /* and the small ones that leave it aslant */
            float xSmall = abs(fract((xAlong - 0.75 * xAcross) * 9.0) - 0.5) * (1.0 / 9.0);

            xVein = max(xVein, 0.45 * (1.0 - smoothstep(0.003, 0.003 + max(0.010, xPixel), xSmall)) * step(xAcross, xHalf) * smoothstep(0.08, 0.2, xPart));
        }
    }
    float xCover = clamp(0.5 - xEdge / xPixel, 0.0, 1.0);

    if ( xCover < 0.1 )
        discard;

    /* veins thinner than a pixel would flicker. Its halves are folded up a little: one of them catches more light */
    xVein *= 1.0 - smoothstep(0.02, 0.07, xPixel);
    float xSide = clamp(v_Leaf.x / max(xPixel, 0.02), -1.0, 1.0);
    vec3  stColor = v_Color * (1.0 + 0.10 * xSide) * mix(0.80, 1.04, smoothstep(0.0, 0.07, -xEdge));

    stColor = mix(stColor, stColor * vec3(1.9, 1.55, 1.5) + 0.015, 0.75 * xVein);
    if ( v_Dark > 0.0 )
    {
        vec3 t = v_Tile.xyz / v_Tile.w;

        stColor *= 1.0 - v_Dark * (1.0 - textureLod(u_ShadowMap, vec3(f.stGrassShadow.v_Atlas.xy + clamp(t.xy, -0.995, 0.995) * f.stGrassShadow.v_Atlas.zw, min(t.z, 1.0)), 0.0));
    }
    o_Color = vec4(mix(v_FogColor.rgb, min(stColor, 1.0), clamp(v_Fog, v_FogColor.a, 1.0)), xCover);
}
