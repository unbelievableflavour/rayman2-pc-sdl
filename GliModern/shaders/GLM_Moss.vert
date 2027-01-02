/*
 ----------------------------------------------------------------------------------------
  GLM_Moss.vert : a layer of the moss on a trunk (GLM_grass.c): the bark's own faces, cut in small
  ones, some way off the bark. GLM_Moss.frag leaves out of each layer what the moss does not reach
 ----------------------------------------------------------------------------------------
 */
#version 450
#extension GL_GOOGLE_include_directive : require
#include "GLM_Scene.glsl"
#include "GLM_Place.glsl"
layout(location = 0) in vec4 a_Position;    /* in the world */
layout(location = 1) in vec4 a_Normal;      /* of all faces that meet there; w: how high the moss is, 0 to 1 */
layout(location = 2) in vec4 a_Color;       /* a: 1 on a wall */
layout(location = 4) in vec4 a_Light;       /* the bark's stored light; a: half of what other light is taken times */
layout(push_constant) uniform GLM_tdstMossPush
{
    uint  ulDraw;
    uint  ulLayer;      /* this one << 16 | how many */
    uint  ulLights;     /* as GLM_Grass.vert's */
    uint  ulGlows;
    uvec4 v_Thing;
} w;
layout(location = 0) out vec3 v_Color;
layout(location = 1) out float v_Fog;
layout(location = 2) flat out vec4 v_FogColor;
layout(location = 3) out vec4 v_Tile;
layout(location = 4) out float v_Dark;
layout(location = 5) out vec3 v_Bark;       /* the place on the bark */
layout(location = 6) out float v_Height;
layout(location = 7) out float v_Front;     /* above 0: seen from outside */
layout(location = 8) out float v_Wall;

#define C_xThick        0.11        /* of the highest moss */
#define C_xMossNear     7.0         /* as GLM_grass.c */
#define C_xMossFar      80.0

/* as GLM_Grass.vert's */
vec3 GLM_fn_vLit(vec3 p, vec3 n, vec3 stAmbient, out vec3 stBlue)
{
    vec3  stSum = stAmbient, stGlow = vec3(0.0), stWay = vec3(0.0);
    float xSum = 0.0, xMul = a_Light.a * 2.0 * (512.0 / 255.0), xHalf = 0.5 * max(p.z, 1.0) * (exp2(C_xGlowStep) - 1.0);
    uint  ulFirst = w.ulLights >> 16, ulEnd = ulFirst + (w.ulLights & 0xFFFFu);

    for ( uint i = ulFirst ; i < ulEnd ; i++ )
        stSum += GLM_fn_vLight(f.a_stLight[f.a_ulObjectLight[i]], p, n, 1.0).rgb;
    for ( uint ulLeft = w.ulGlows ; ulLeft != 0u ; ulLeft &= ulLeft - 1u )
    {
        GLM_tdstGlow g = f.a_stGlow[findLSB(ulLeft)];
        vec3  v = p - g.v_Position;

        v.z *= g.xReach / (g.xReach + xHalf);
        float xR2 = dot(v, v), xFall = max(1.0 - xR2 * g.xSpan, 0.0);
        vec3  stLight = g.v_Color * (xFall * xFall);
        float xLight = max(stLight.r, max(stLight.g, stLight.b));

        stGlow += stLight;
        stWay += v * (xLight * inversesqrt(max(xR2, 1e-6)));
        xSum += xLight;
    }
    stGlow *= max(0.5 - 0.5 * dot(n, stWay / max(xSum, 1e-6)), 0.0);
    stBlue = stGlow * xMul * (max(stGlow.b - max(stGlow.r, stGlow.g), 0.0) / max(stGlow.b, 1e-6));
    return clamp(a_Light.rgb + (stSum + stGlow) * xMul, 0.0, 1.0);
}

void main()
{
    GLM_tdstDraw d = f.a_stDraw[w.ulDraw];
    vec3  stNormal = normalize(a_Normal.xyz), stBlue;
    float xLayer = (float(w.ulLayer >> 16) + 0.5) / float(w.ulLayer & 0xFFFFu);
    vec3  cam = GLM_fn_vToCamera(d, vec4(a_Position.xyz + stNormal * (0.008 + C_xThick * xLayer), 1.0));
    vec4  stFoot = vec4(GLM_fn_vToCamera(d, vec4(a_Position.xyz, 1.0)), 1.0);
    vec3  stUp = vec3(dot(d.a3_v_Camera[0].xyz, stNormal), dot(d.a3_v_Camera[1].xyz, stNormal), dot(d.a3_v_Camera[2].xyz, stNormal));

    gl_Position = GLM_fn_vToScreen(cam, 0.0);
    v_Bark = a_Position.xyz;
    v_Wall = a_Color.a;
    /* far away it goes back into the bark */
    v_Height = a_Normal.w * smoothstep(0.0, 0.5, clamp((C_xMossFar - length(stFoot.xyz)) / (C_xMossFar - C_xMossNear), 0.0, 1.0));
    v_Front = 0.15 - dot(stFoot.xyz, stUp) / max(length(stFoot.xyz), 0.01);

    vec3 stGround = a_Color.rgb * GLM_fn_vLit(stFoot.xyz, stUp, d.v_ColorsAdd.rgb, stBlue);

    v_Color = min(stGround + stBlue * (max(a_Color.r, max(a_Color.g, a_Color.b)) - a_Color.rgb) * C_xBlue, 1.0);

    GLM_tdstShadow s = f.stGrassShadow;
    float xBehind = dot(stFoot.xyz - s.v_Center, s.v_Way) * s.xSlope;

    v_Tile = vec4(dot(s.a4_v_Tile[0], stFoot), dot(s.a4_v_Tile[1], stFoot), dot(s.a4_v_Tile[2], stFoot), dot(s.a4_v_Tile[3], stFoot));
    v_Dark = xBehind < 1.0 ? s.xShare * smoothstep(0.05, 0.35, -dot(stUp, s.v_Way)) * (1.0 - max(xBehind, 0.0)) : 0.0;

    vec2 stFog = GLM_fn_vPixelFog(d, cam.z);
    v_Fog = stFog.x;
    v_FogColor = vec4(unpackUnorm4x8(d.ulFogColor).rgb, stFog.y);
}
