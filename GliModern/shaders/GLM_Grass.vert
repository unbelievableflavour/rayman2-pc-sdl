/*
 ----------------------------------------------------------------------------------------
  GLM_Grass.vert : the blades of a clump of grass (GLM_grass.c): no mesh, their corners are
  counted. A blade is two pieces and a tip near the camera, one triangle farther away. What moves it
  goes with the square of the height, and its tip sinks as it leans: it keeps its length.
 ----------------------------------------------------------------------------------------
 */
#version 450
#extension GL_GOOGLE_include_directive : require
#include "GLM_Scene.glsl"
#include "GLM_Place.glsl"
layout(location = 0) in vec4 a_Position;    /* in the world; w: its rank in its cell */
layout(location = 1) in vec4 a_Normal;      /* w: how high it may be, 0 to 1 */
layout(location = 2) in vec4 a_Color;       /* the ground's texel; a: how near a ledge is, 1: at its edge */
layout(location = 3) in uint a_Seed;        /* near a ledge the first byte: the way to it, the second: how what is beyond it falls, 0: it is a wall */
layout(location = 4) in vec4 a_Light;       /* the ground's stored light; a: half of what other light is taken times */
layout(push_constant) uniform GLM_tdstGrassPush
{
    uint  ulDraw;
    uint  ulKind;       /* 1: blades of one triangle, 2: ivy on a wall */
    uint  ulLights;     /* those that move: in the objects' lists, the first << 16 | how many */
    uint  ulGlows;      /* a bit for each that reaches the cell */
    uvec4 v_Thing;      /* records + 1 of who and what is here: a3_v_Camera is the world to its box, or v_UV its feet as v_GrassFeet */
} w;
layout(location = 0) out vec3 v_Color;
layout(location = 1) out float v_Fog;
layout(location = 2) flat out vec4 v_FogColor;  /* a: the least that is left of the colour */
layout(location = 3) flat out vec4 v_Tile;      /* of the blade's foot in the actor's shadow (GLM_Shade.vert) */
layout(location = 4) flat out float v_Dark;     /* how much of the light that shadow takes there; 0: none */
layout(location = 5) out vec4 v_Leaf;           /* GLM_Ivy.frag: where on its leaf */

#define C_xHeight       0.34        /* of a blade, on average */
#define C_xWidth        0.021       /* half of it where it is widest */
#define C_xSpread       0.17        /* a clump's radius */
#define C_xLeastPixels  0.55        /* half a blade is never narrower: a thinner one would flicker */
#define C_xDeep         0.03        /* it starts so far under the ground: its foot is not seen */
#define C_xNear         9.0         /* as GLM_grass.c: the clumps thin out from here on */
#define C_xLedge        0.8         /* as GLM_grass.c */
#define C_xSteepest     4.0
#define C_xClumpReach   2.0         /* no part of a clump is farther from its middle, leaning over a ledge too */
#define C_xIvyNear      14.0        /* as GLM_grass.c */
#define C_xIvyFar       70.0
#define C_xIvyLong      0.64        /* a leaf, on average */
#define C_xIvySpread    0.42        /* a bunch's radius */
#define C_xReach        0.85        /* who walks through the grass pushes it aside up to here */

/* where on a blade its corners are: which side, how high. Its three triangles share the five (GLM_grass.c GLM_fn_vWriteBladeIndices) */
const vec2 a5_v_Corner[5] = vec2[5]( vec2(-0.35, 0.0), vec2(0.35, 0.0), vec2(-1.0, 0.4), vec2(1.0, 0.4), vec2(0.0, 1.0) );
const vec2 a5_v_Leaf[5] = vec2[5]( vec2(-0.48, -0.12), vec2(0.48, -0.12), vec2(-0.48, 0.34), vec2(0.48, 0.60), vec2(0.20, 1.12) );
const vec2 a3_v_SimpleLeaf[3] = vec2[3]( vec2(-0.98, -0.10), vec2(0.98, -0.10), vec2(0.0, 1.30) );
const vec2 a3_v_Simple[3] = vec2[3]( vec2(-1.0, 0.0), vec2(1.0, 0.0), vec2(0.0, 1.0) );

float GLM_fn_xRandom(inout uint ulState)
{
    ulState = ulState * 747796405u + 2891336453u;
    uint ulWord = ((ulState >> ((ulState >> 28) + 4u)) ^ ulState) * 277803737u;
    return float(((ulWord >> 22) ^ ulWord) >> 8) * (1.0 / 16777216.0);
}

/* the wind at a place, -0.4 to 1 or so in the open: long gusts that travel, and a flutter of each blade. Every speed is a whole number of turns in
   v_GrassWind.x's */
vec2 GLM_fn_vWind(vec2 stAt, float xOwn)
{
    float t = f.v_GrassWind.x;
    float xGust = sin(dot(stAt, vec2(0.21, 0.13)) - 17.0 * t) + 0.6 * sin(dot(stAt, vec2(-0.11, 0.37)) - 27.0 * t);
    float xFlutter = sin(dot(stAt, vec2(1.3, 1.9)) + xOwn * 6.2832 - 71.0 * t);

    return f.v_GrassWind.z * (vec2(0.83, 0.56) * (0.22 + 0.26 * xGust + 0.10 * xFlutter) + vec2(-0.56, 0.83) * 0.07 * sin(xOwn * 6.2832 + 53.0 * t));
}

/* how a blade leans beside someone's feet; w: 0: there is no one */
vec2 GLM_fn_vPush(vec2 stLean, vec3 stRoot, vec4 stFeet)
{
    vec2  stAway = stRoot.xy - stFeet.xy;
    float xAway = length(stAway);

    return mix(stLean, stAway / max(xAway, 0.05) * 1.6,
               stFeet.w * (1.0 - smoothstep(0.25, C_xReach, xAway)) * (1.0 - smoothstep(0.25, 0.9, abs(stRoot.z - stFeet.z))));
}

/* the ground's light at the foot, its normal n, all in camera space: the stored one, and what the scene's shader sums there */
vec3 GLM_fn_vLit(vec3 p, vec3 n, vec3 stAmbient, out vec3 stBlue)
{
    vec3  stSum = stAmbient, stGlow = vec3(0.0), stWay = vec3(0.0);
    float xSum = 0.0, xMul = a_Light.a * 2.0 * (512.0 / 255.0), xHalf = 0.5 * max(p.z, 1.0) * (exp2(C_xGlowStep) - 1.0);
    uint  ulFirst = w.ulLights >> 16, ulEnd = ulFirst + (w.ulLights & 0xFFFFu);

    for ( uint i = ulFirst ; i < ulEnd ; i++ )
        stSum += GLM_fn_vLight(f.a_stLight[f.a_ulObjectLight[i]], p, n, 1.0).rgb;
    /* GLM_Glow.frag */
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

/* a corner of an ivy leaf, in the world: it lies on the wall with its tip down, and the wind lifts it. stSide: across it */
vec3 GLM_fn_vLeaf(vec3 stRoot, vec3 n, inout uint ulState, float xGrown, float t, out vec3 stSide, out float xOwn, out float xLong)
{
    vec3  stAcross = normalize(cross(n, abs(n.z) < 0.9 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0))), stDown = cross(stAcross, n);
    float xTurn = GLM_fn_xRandom(ulState) * 6.2832, xOut = sqrt(GLM_fn_xRandom(ulState)) * C_xIvySpread, xWay = (GLM_fn_xRandom(ulState) - 0.5) * 1.7;
    float xLayer = GLM_fn_xRandom(ulState);

    if ( stDown.z > 0.0 )
        stDown = -stDown;
    xOwn = GLM_fn_xRandom(ulState);
    xLong = C_xIvyLong * (0.65 + 0.7 * xOwn) * a_Normal.w * xGrown;
    stRoot += (stAcross * cos(xTurn) + stDown * sin(xTurn)) * xOut;

    /* who climbs here presses the leaves to the wall: from the feet to over the head */
    vec3  stBody = stRoot - f.v_GrassFeet.xyz;
    float xNobody = 1.0;

    stBody.z -= clamp(stBody.z, 0.0, 1.8);
    if ( f.v_GrassFeet.w > 0.0 )
        xNobody = smoothstep(0.5, 1.3, length(stBody));

    vec2  stWind = GLM_fn_vWind(stRoot.xy + stRoot.z * vec2(0.4, 0.7), xOwn);
    float xSway = dot(stWind, vec2(0.83, 0.56)), xFlap = dot(stWind, vec2(-0.56, 0.83));
    vec3  stWay = normalize(stDown * cos(xWay) + stAcross * (sin(xWay) + 0.55 * xSway + 2.0 * xFlap) + n * (0.28 + 0.45 * max(xSway, 0.0)) * xNobody);

    /* it is turned about its own length a little: each catches the light otherwise */
    stSide = normalize(cross(stWay, n) + n * (0.4 * (GLM_fn_xRandom(ulState) - 0.5) + 1.2 * xFlap) * xNobody);
    return stRoot + n * (0.03 + 0.17 * xLayer * xNobody) + stWay * (t * xLong);
}

void main()
{
    GLM_tdstDraw d = f.a_stDraw[w.ulDraw];
    bool  bSimple = (w.ulKind & 1u) != 0u, bIvy = (w.ulKind & 2u) != 0u;
    uint  ulCorners = bSimple ? 3u : 5u;
    uint  ulBlade = uint(gl_VertexIndex) / ulCorners, ulCorner = uint(gl_VertexIndex) % ulCorners;
    vec2  stCorner = bSimple ? a3_v_Simple[ulCorner] : a5_v_Corner[ulCorner];
    vec3  stRoot = a_Position.xyz, stNormal = normalize(a_Normal.xyz);
    uint  ulClump = a_Seed, ulState = a_Seed + ulBlade * 7919u;
    vec3  stMiddle = GLM_fn_vToCamera(d, vec4(stRoot, 1.0));
    float xDistance = length(stMiddle);

    /* what is left at this distance (GLM_grass.c GLM_fn_xShareAt): a clump shrinks into the ground before it goes */
    vec2  stRange = bIvy ? vec2(C_xIvyNear, C_xIvyFar) : vec2(C_xNear, f.v_GrassWind.w);
    float xNear = clamp((stRange.y - xDistance) / (stRange.y - stRange.x), 0.0, 1.0);
    float xAll = bIvy ? 1.0 : f.v_GrassWind.y;       /* Moderate is the grass's */
    float xShare = 1.1 * xAll * xNear * xNear;
    float xGrown = smoothstep(0.0, 1.0, clamp((xShare - a_Position.w) / (0.1 * xAll + 0.02), 0.0, 1.0));

    /* nothing of a clump that has gone, is behind the camera or beside the picture is seen: no light, no wind for it */
    vec4  stMidScreen = GLM_fn_vToScreen(stMiddle, 0.0);
    vec2  stReach = C_xClumpReach * (2.0 * abs(f.v_Projection.xy) / f.v_Screen.xy + abs(2.0 * f.v_Projection.zw / f.v_Screen.xy - 1.0) + 1.0);

    /* the bark is not drawn from behind */
    if ( bIvy && dot(stMiddle, vec3(dot(d.a3_v_Camera[0].xyz, stNormal), dot(d.a3_v_Camera[1].xyz, stNormal), dot(d.a3_v_Camera[2].xyz, stNormal))) > 0.1 )
        xGrown = 0.0;
    if ( xGrown <= 0.0 || stMiddle.z < -C_xClumpReach || any(greaterThan(abs(stMidScreen.xy), max(stMiddle.z, 0.0) + stReach)) )
    {
        gl_Position = vec4(0.0, 0.0, 0.0, 1.0);
        v_Color = vec3(0.0);
        v_Fog = v_Dark = 0.0;
        v_Leaf = vec4(0.0);
        v_FogColor = v_Tile = vec4(0.0);
        return;
    }

    GLM_fn_xRandom(ulState);

    float t = stCorner.y, xOwn, xTone;
    vec3  cam;

    v_Leaf = vec4(0.0);

    if ( bIvy )
    {
        vec3  stSide, stPoint;
        float xLong;

        stCorner = bSimple ? a3_v_SimpleLeaf[ulCorner] : a5_v_Leaf[ulCorner];
        t = stCorner.y;
        stPoint = GLM_fn_vLeaf(stRoot, stNormal, ulState, xGrown, t, stSide, xOwn, xLong);
        xTone = GLM_fn_xRandom(ulState);
        v_Leaf = vec4(stCorner, GLM_fn_xRandom(ulState), GLM_fn_xRandom(ulState) < 0.5 ? -1.0 : 1.0);
        cam = GLM_fn_vToCamera(d, vec4(stPoint + stSide * (stCorner.x * v_Leaf.w * xLong * (1.0 + 0.5 * (1.0 - xNear))), 1.0));
    }
    else
    {
    float xTurn = GLM_fn_xRandom(ulState) * 6.2832, xOut = sqrt(GLM_fn_xRandom(ulState));
    xOwn = GLM_fn_xRandom(ulState);
    xTone = GLM_fn_xRandom(ulState);
    vec2  stOut = vec2(cos(xTurn), sin(xTurn)) * xOut;
    float xFace = GLM_fn_xRandom(ulState) * 6.2832;
    float xTall = C_xHeight * (0.6 + 0.8 * GLM_fn_xRandom(ulState)) * (0.75 + 0.5 * GLM_fn_xRandom(ulClump)) * a_Normal.w;

    /* a ledge: no blade beside the ground, and those at its edge lean over it, some more than others. A wall: none goes into it */
    float xWay = float(a_Seed & 255u) * (6.2832 / 256.0), xToEdge = (1.0 - a_Color.a) * C_xLedge;
    vec2  stWay = vec2(cos(xWay), sin(xWay)), stAt = stOut * C_xSpread;
    float xFall = float((a_Seed >> 8) & 255u) * (C_xSteepest / 255.0);
    bool  bLedge = a_Color.a > 0.0 && xFall > 0.0, bWall = a_Color.a > 0.0 && xFall == 0.0;

    if ( bLedge || bWall )
        stAt -= stWay * max(dot(stAt, stWay) - xToEdge + 0.01, 0.0);
    stRoot.xy += stAt;
    stRoot.z -= dot(stNormal.xy, stAt) / max(stNormal.z, 0.3);
    xToEdge -= dot(stAt, stWay);
    float xOver = bLedge ? smoothstep(0.0, 1.0, 1.0 - xToEdge / C_xLedge) * (0.55 + 0.45 * xOwn) : 0.0;

    /* no blade in what stands here */
    for ( int i = 0 ; i < 4 && w.v_Thing[i] != 0u ; i++ )
    {
        GLM_tdstDraw t = f.a_stDraw[w.v_Thing[i] - 1u];
        vec3 stIn = abs(GLM_fn_vToCamera(t, vec4(stRoot, 1.0)));

        if ( t.v_UV.w == 0.0 )
            xGrown *= smoothstep(0.85, 1.0, max(max(stIn.x, stIn.y), stIn.z));
    }
    xTall *= xGrown;

    /* leaning: outwards, with the wind, and away from who walks here */
    vec2  stLean = stOut * 0.35 + vec2(cos(xFace), sin(xFace)) * 0.18 + GLM_fn_vWind(stRoot.xy, xOwn);

    if ( bWall )
        stLean -= stWay * (max(dot(stLean, stWay), 0.0) + 0.12) * (1.0 - smoothstep(0.15, 0.55, xToEdge));
    stLean += stWay * mix(0.9, 1.5, clamp(xFall, 0.0, 1.0)) * xOver;
    xTall *= 1.0 + 0.45 * xOver;
    stLean = GLM_fn_vPush(stLean, stRoot, f.v_GrassFeet);
    for ( int i = 0 ; i < 4 && w.v_Thing[i] != 0u ; i++ )
        stLean = GLM_fn_vPush(stLean, stRoot, f.a_stDraw[w.v_Thing[i] - 1u].v_UV);

    vec2  stAside = stLean * t * t;
    vec3  stPoint = stRoot + vec3(stAside, t / sqrt(1.0 + dot(stAside, stAside))) * xTall;
    if ( dot(stAside, stAside) > 0.0 )
        stPoint.xy = stRoot.xy + stAside / sqrt(1.0 + dot(stAside, stAside)) * xTall;
    if ( bWall )
        stPoint.xy -= stWay * max(dot(stPoint.xy - stRoot.xy, stWay) - max(xToEdge - 0.02, 0.0), 0.0);
    /* it lies on the slope at most */
    stPoint.z = max(stPoint.z, stRoot.z - dot(stNormal.xy, stPoint.xy - stRoot.xy) / max(stNormal.z, 0.3) + 0.02 * t);

    /* past the edge it hangs, or lies on the bank there */
    if ( bLedge )
    {
        float xPast = max(dot(stPoint.xy - stRoot.xy, stWay) - xToEdge, 0.0);

        stPoint.z -= min(1.3, xFall) * xPast * xOver;
    }
    stPoint.z -= C_xDeep * (1.0 - t);

    cam = GLM_fn_vToCamera(d, vec4(stPoint, 1.0));
    vec3  stSide = vec3(dot(d.a3_v_Camera[0].xy, vec2(-sin(xFace), cos(xFace))), dot(d.a3_v_Camera[1].xy, vec2(-sin(xFace), cos(xFace))), 0.0);
    float xLength = length(stSide.xy);

    /* seen from its edge a blade would be gone: it turns to the camera as far as it needs to */
    stSide = xLength > 0.05 ? stSide / xLength * max(xLength, 0.6) : vec3(0.6, 0.0, 0.0);
    float xHalf = max(C_xWidth * (0.8 + 0.6 * xOwn) * (1.0 + 1.3 * (1.0 - xNear)), C_xLeastPixels * cam.z / abs(f.v_Projection.x * f.v_Target.x));
    cam += stSide * (stCorner.x * xHalf * step(0.001, xGrown));
    }
    gl_Position = GLM_fn_vToScreen(cam, 0.0);

    /* the ground's colour at the foot, so nothing shows where a clump begins; lighter towards the tip */
    vec4 stFoot = vec4(GLM_fn_vToCamera(d, vec4(stRoot, 1.0)), 1.0);
    vec3 stUp = vec3(dot(d.a3_v_Camera[0].xyz, stNormal), dot(d.a3_v_Camera[1].xyz, stNormal), dot(d.a3_v_Camera[2].xyz, stNormal)), stBlue;
    vec3 stGround = a_Color.rgb * GLM_fn_vLit(stFoot.xyz, stUp, d.v_ColorsAdd.rgb, stBlue);

    stGround = min(stGround + stBlue * (max(a_Color.r, max(a_Color.g, a_Color.b)) - a_Color.rgb) * C_xBlue, 1.0);
    v_Color = stGround * mix(0.92, 1.22 + 0.30 * (xTone - 0.5), t) * mix(vec3(1.0), vec3(1.06, 1.02, 0.86), t * xOwn);
    /* dark at the stalk, where another leaf lies over it; here and there is a young one, in the same light */
    if ( bIvy )
        v_Color = min(mix(stGround, stGround * vec3(1.22, 1.20, 1.0), step(0.88, xTone)), 1.0) * mix(0.62, 0.95 + 0.45 * xOwn, t);

    GLM_tdstShadow s = f.stGrassShadow;
    float xBehind = dot(stFoot.xyz - s.v_Center, s.v_Way) * s.xSlope;

    v_Tile = vec4(dot(s.a4_v_Tile[0], stFoot), dot(s.a4_v_Tile[1], stFoot), dot(s.a4_v_Tile[2], stFoot), dot(s.a4_v_Tile[3], stFoot));
    v_Dark = xBehind < 1.0 && max(abs(v_Tile.x), abs(v_Tile.y)) < v_Tile.w
             ? s.xShare * smoothstep(0.05, 0.35, -dot(stUp, s.v_Way)) * (1.0 - max(xBehind, 0.0)) : 0.0;

    vec2 stFog = GLM_fn_vPixelFog(d, cam.z);
    v_Fog = stFog.x;
    v_FogColor = vec4(unpackUnorm4x8(d.ulFogColor).rgb, stFog.y);
}
