/*
 ----------------------------------------------------------------------------------------
  GLM_Ivy.frag : what grows on the climbing plants, in the manner of the game's own pictures: plump
  hearts, and a tendril with a curl here and there. The corners GLM_Grass.vert makes only hold
  them, the shapes are cut out here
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
layout(location = 5) in vec4 v_Leaf;        /* its stalk is at 0, 0, its tip at 0, 1; z: which one, w: -1: seen in a mirror */
layout(location = 0) out vec4 o_Color;

#define C_xTendrils     0.08        /* so many of them are no leaf */

/* how far outside of a curl a place is that winds in round its middle; counted from the right, upwards */
float GLM_fn_xCurl(vec2 p, float xReach, float xTurns, float xThick)
{
    float xR = length(p), xTurn = fract(atan(p.y, p.x) * (1.0 / 6.2832)), xBest = 1.0;

    for ( int i = 0 ; i < 3 ; i++ )
    {
        float xPart = (xTurn + float(i)) / xTurns;

        if ( xPart > 1.0 )
            break;
        xBest = min(xBest, abs(xR - xReach * (1.0 - 0.86 * xPart)) - xThick * (1.0 - 0.45 * xPart));
    }
    /* its end is a knob */
    float xEnd = 6.2832 * xTurns, xKnob = length(p - xReach * 0.14 * vec2(cos(xEnd), sin(xEnd))) - xThick * 0.95;

    return min(xBest, xKnob);
}

/* the middle vein is bent */
float GLM_fn_xMiddle(float y)
{
    return 0.07 * sin(3.2 * y);
}

/* a plump heart. xBulge: 0 at its border, 1 on its top */
float GLM_fn_xHeart(vec2 p, out float xBulge)
{
    float a = abs(p.x - GLM_fn_xMiddle(p.y)), q = (a - 0.19) / 0.19, s = (p.y - 0.20) / 0.62;
    float xHalf = 0.43 * (s < 0.0 ? sqrt(max(1.0 - 2.5 * s * s, 0.0)) : 0.5 + 0.5 * cos(3.1416 * min(s, 1.0)));
    float xBody = max((a - xHalf) * 0.75, max(0.11 * q * q - 0.10 - p.y, p.y - 0.82) * 0.7);

    xBulge = sqrt(clamp(-4.2 * xBody, 0.0, 1.0));
    return xBody;
}

/* a tendril with a curl, as the climbing plants in the game's own pictures have */
float GLM_fn_xTendril(vec2 p, out float xBulge)
{
    p = (p - vec2(0.10, 0.0)) * (1.0 / 0.85);

    float xCurl = GLM_fn_xCurl(p - vec2(-0.02, 0.60), 0.26, 2.1, 0.046), xUp = clamp(p.y / 0.60, 0.0, 1.0);
    float xStem = p.y > -0.06 && p.y < 0.615 ? (abs(p.x - 0.24 * smoothstep(0.0, 1.0, xUp)) - 0.046 - 0.02 * (1.0 - xUp)) * 0.8 : 1.0;
    float xOut = min(xCurl, xStem);

    xBulge = clamp(-24.0 * xOut, 0.0, 1.0);
    return 0.85 * xOut;
}

void main()
{
    vec2  stWide = fwidth(v_Leaf.xy);
    float xPixel = max(max(stWide.x, stWide.y), 1e-4), xBulge, xVein = 0.0;
    bool  bTendril = v_Leaf.z < C_xTendrils;
    float xEdge = bTendril ? GLM_fn_xTendril(v_Leaf.xy, xBulge) : GLM_fn_xHeart(v_Leaf.xy, xBulge);
    float xCover = clamp(0.5 - xEdge / xPixel, 0.0, 1.0);

    if ( xCover < 0.1 )
        discard;

    /* painted as the game's own: fat light veins, a few only, that bend towards the tip */
    if ( !bTendril )
    {
        float x = abs(v_Leaf.x - GLM_fn_xMiddle(v_Leaf.y)), xSoft = max(0.012, xPixel);
        float xRib = 0.020 * (1.0 - 0.6 * clamp(v_Leaf.y, 0.0, 1.0));
        float xSide = abs(fract((v_Leaf.y - 0.75 * x - 0.6 * x * x) * 4.2 + 0.25) - 0.5) * (1.0 / 4.2);

        xVein = (1.0 - smoothstep(xRib, xRib + xSoft, x)) * step(0.02, v_Leaf.y) * (1.0 - smoothstep(0.55, 0.72, v_Leaf.y));
        xVein = max(xVein, 0.55 * (1.0 - smoothstep(0.007, 0.007 + xSoft, xSide)) * smoothstep(0.04, 0.10, -xEdge) * step(v_Leaf.y - 0.75 * x, 0.58) * step(0.06, v_Leaf.y - 0.75 * x));
        /* thinner than a pixel they would flicker */
        xVein *= 1.0 - smoothstep(0.03, 0.09, xPixel);
    }

    /* round as a cushion: light where it bulges to the light, and the shade is purple, not black */
    float xLight = clamp(0.62 * xBulge + 0.38 * (0.5 - 1.1 * v_Leaf.x * v_Leaf.w), 0.0, 1.0);
    vec3  stColor = v_Color * mix(vec3(0.62, 0.40, 0.95), vec3(1.16, 1.10, 0.86), smoothstep(0.05, 0.75, xLight));

    stColor = mix(stColor, v_Color * vec3(1.75, 1.45, 1.35) + 0.02, 0.75 * xVein);
    if ( v_Dark > 0.0 )
    {
        vec3 t = v_Tile.xyz / v_Tile.w;

        stColor *= 1.0 - v_Dark * (1.0 - textureLod(u_ShadowMap, vec3(f.stGrassShadow.v_Atlas.xy + clamp(t.xy, -0.995, 0.995) * f.stGrassShadow.v_Atlas.zw, min(t.z, 1.0)), 0.0));
    }
    o_Color = vec4(mix(v_FogColor.rgb, min(stColor, 1.0), clamp(v_Fog, v_FogColor.a, 1.0)), xCover);
}
