#version 440

/*
MIT License

Copyright (c) NaughtyDuk

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/

// The glass of the bar and of everything that hangs from it (bar/FrameGlass),
// as one piece. Its outline is the smooth union of up to eight boxes, cut at
// the bar's ends; the screen behind it (`source`, a texture made by the
// shell) is bent only along a rim at the outline, blurred, colored, and kept
// within a luminance the text can be read on. Nothing here moves by itself.
// Every length is in the window's units, from its top-left corner. Compiled
// by install.sh into a .qsb that is not in the repo.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pixelRatio;    // screen pixels per unit
    vec2 itemPos;        // this item in the window
    vec2 itemSize;
    vec2 clipX;          // nothing before or past these x: the bar's ends
    vec4 srcRect;        // the texture's place in the window: x, y, width, height
    vec4 box0;           // the boxes: x, y, width, height (the first is the bar)
    vec4 box1;
    vec4 box2;
    vec4 box3;
    vec4 box4;
    vec4 box5;
    vec4 box6;
    vec4 box7;
    vec4 corner0;        // their corners' radii: top-left, top-right, bottom-right, bottom-left
    vec4 corner1;
    vec4 corner2;
    vec4 corner3;
    vec4 corner4;
    vec4 corner5;
    vec4 corner6;
    vec4 corner7;
    vec4 neckA;          // how widely boxes 0 to 3 join what came before (0's is not used)
    vec4 neckB;          // and boxes 4 to 7
    vec4 rimBar;         // the bar's rim: its width, pull and lip; w: the bar's edge (y)
    vec4 rimPanel;       // the panels' rim, the same; w: over how far past the edge it becomes theirs
    vec4 look;           // intensity, shine, aberration (0-1); w: the panels' way, 1 down, -1 up
    vec4 blurLimit;      // blur radius (bar, panels), luminance limit (bar, panels)
    vec4 tint;           // the glass's color, its strength as alpha (premultiplied)
    vec4 ground;         // what is added where the limit asks for it (opaque)
    vec4 light;          // the rim's light (opaque)
    float boxCount;
    float side;          // 1: never lighter than the limit (light text); -1: never darker
};

layout(binding = 1) uniform sampler2D source;

const int TAPS = 12;
const float GOLDEN_ANGLE = 2.39996323;
// Where the light comes from: the top left (y grows downwards)
const vec2 LIGHT = vec2(-0.5547, -0.8321);
// How far around a point the first step of the limit looks
const float AROUND = 48.0;

// MATH BEGIN: numbers only, no vector and no texture. The tests read this
// block out of this file and run it as it is

// Signed distance (negative inside) to a box with a radius per corner, each
// at least `soften`
float boxDistance(float px, float py, float x, float y, float w, float h, float tl, float tr, float br, float bl, float soften) {
    float hw = w * 0.5;
    float hh = h * 0.5;
    float cx = px - (x + hw);
    float cy = py - (y + hh);
    float own = cy < 0.0 ? (cx < 0.0 ? tl : tr) : (cx < 0.0 ? bl : br);
    float r = min(max(own, soften), min(hw, hh));
    float qx = abs(cx) - hw + r;
    float qy = abs(cy) - hh + r;
    float ox = max(qx, 0.0);
    float oy = max(qy, 0.0);
    return min(max(qx, qy), 0.0) + sqrt(ox * ox + oy * oy) - r;
}

// The union of two distances, rounded over `neck` where they meet
float smoothUnion(float a, float b, float neck) {
    if (neck <= 0.0) {
        return min(a, b);
    }
    float t = max(neck - abs(a - b), 0.0) / neck;
    return min(a, b) - t * t * neck * 0.25;
}

// Signed distance to the whole glass
float outline(float px, float py, float soften) {
    float d = boxDistance(px, py, box0.x, box0.y, box0.z, box0.w, corner0.x, corner0.y, corner0.z, corner0.w, soften);
    if (boxCount > 1.5) {
        d = smoothUnion(d, boxDistance(px, py, box1.x, box1.y, box1.z, box1.w, corner1.x, corner1.y, corner1.z, corner1.w, soften), neckA.y);
    }
    if (boxCount > 2.5) {
        d = smoothUnion(d, boxDistance(px, py, box2.x, box2.y, box2.z, box2.w, corner2.x, corner2.y, corner2.z, corner2.w, soften), neckA.z);
    }
    if (boxCount > 3.5) {
        d = smoothUnion(d, boxDistance(px, py, box3.x, box3.y, box3.z, box3.w, corner3.x, corner3.y, corner3.z, corner3.w, soften), neckA.w);
    }
    if (boxCount > 4.5) {
        d = smoothUnion(d, boxDistance(px, py, box4.x, box4.y, box4.z, box4.w, corner4.x, corner4.y, corner4.z, corner4.w, soften), neckB.x);
    }
    if (boxCount > 5.5) {
        d = smoothUnion(d, boxDistance(px, py, box5.x, box5.y, box5.z, box5.w, corner5.x, corner5.y, corner5.z, corner5.w, soften), neckB.y);
    }
    if (boxCount > 6.5) {
        d = smoothUnion(d, boxDistance(px, py, box6.x, box6.y, box6.z, box6.w, corner6.x, corner6.y, corner6.z, corner6.w, soften), neckB.z);
    }
    if (boxCount > 7.5) {
        d = smoothUnion(d, boxDistance(px, py, box7.x, box7.y, box7.z, box7.w, corner7.x, corner7.y, corner7.z, corner7.w, soften), neckB.w);
    }
    return max(d, max(clipX.x - px, px - clipX.y));
}

// 0 on the bar, 1 on what hangs from it, changing without a step past the
// bar's edge: the rim, the blur and the limit follow it
float hangAt(float py) {
    return smoothstep(0.0, rimPanel.w, (py - rimBar.w) * look.w);
}

// Across the rim: 1 on the outline, 0 where the rim ends and beyond
float edgeAt(float depth, float width) {
    return width > 0.0 ? 1.0 - smoothstep(0.0, width, depth) : 0.0;
}

// How far out the rim reads: the pull along all of it, the lip only on its
// last pixels
float shiftAt(float edge, float pull, float lip) {
    return edge * pull + pow(edge, 10.0) * lip;
}

float linear(float v) {
    return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4);
}

float luminance(float r, float g, float b) {
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
}

// The least ground that brings a color within the limit (0: it already is),
// rounded to the safe side
float groundFor(float r, float g, float b, float limit) {
    if ((luminance(r, g, b) - limit) * side <= 0.0) {
        return 0.0;
    }
    float lo = 0.0;
    float hi = 1.0;
    for (int i = 0; i < 7; ++i) {
        float m = 0.5 * (lo + hi);
        if ((luminance(mix(r, ground.x, m), mix(g, ground.y, m), mix(b, ground.z, m)) - limit) * side > 0.0) {
            lo = m;
        } else {
            hi = m;
        }
    }
    return hi;
}

// The thin light on the outline and its soft echo, gone before any text
float shineAt(float depth) {
    return max(1.0 - smoothstep(0.0, 1.5, depth), 0.3 * exp(-depth / 2.5)) * (1.0 - smoothstep(3.0, 6.0, depth));
}

// One axis of a read that must stay inside what was captured (lo to hi): the
// shift stays whole up to half the room on its side, then shrinks without
// ever reaching the edge. A hard stop at the edge draws a line along it
float keptAxis(float start, float shift, float lo, float hi) {
    float room = max(shift < 0.0 ? start - lo : hi - start, 0.0);
    float knee = 0.5 * room;
    if (knee <= 0.0) {
        return start;
    }
    float a = abs(shift);
    float over = max(a - knee, 0.0);
    return start + sign(shift) * (min(a, knee) + over * knee / (over + knee));
}

// How many pixels of the picture one pixel of the rim reads across: near the
// outline the shift grows fast, and reading that at the blur's level alone
// leaves the colored band in steps
float squeezeAt(float depth, float width, float pull, float lip, float intensity) {
    float a = intensity * shiftAt(edgeAt(max(depth - 0.5, 0.0), width), pull, lip);
    float b = intensity * shiftAt(edgeAt(depth + 0.5, width), pull, lip);
    return 1.0 + abs(a - b);
}

// MATH END

// The window's units to the texture's coordinates, kept inside it
vec2 sourceUv(vec2 px) {
    vec2 inset = 0.5 / (srcRect.zw * pixelRatio);
    return clamp((px - srcRect.xy) / srcRect.zw, inset, 1.0 - inset);
}

// Where the rim reads, from px towards `to`, kept inside what was captured
// without a hard stop (keptAxis on each axis)
vec2 kept(vec2 start, vec2 to) {
    vec2 hi = srcRect.xy + srcRect.zw;
    return vec2(keptAxis(start.x, to.x - start.x, srcRect.x, hi.x),
                keptAxis(start.y, to.y - start.y, srcRect.y, hi.y));
}

// The screen around px, blurred over `radius`: a few reads on a spiral, from
// mip levels as coarse as the gaps between them, and never finer than what
// one pixel of the rim reads across (`squeeze`)
vec3 frosted(vec2 px, float radius, float squeeze) {
    float squeezed = log2(max(1.0, squeeze * pixelRatio));
    if (radius < 0.5) {
        return textureLod(source, sourceUv(px), squeezed).rgb;
    }
    float lod = max(log2(max(1.0, radius * pixelRatio * 0.5)), squeezed);
    vec3 sum = vec3(0.0);
    for (int i = 0; i < TAPS; ++i) {
        float k = float(i) + 0.5;
        float reach = radius * sqrt(k / float(TAPS));
        float angle = k * GOLDEN_ANGLE;
        sum += textureLod(source, sourceUv(px + reach * vec2(cos(angle), sin(angle))), lod).rgb;
    }
    return sum / float(TAPS);
}

// Outward direction of the outline nearest to px, on an outline whose corners
// are at least as round as the rim is wide, so it turns without flipping
vec2 outward(vec2 px, float soften) {
    vec2 g = vec2(outline(px.x + 1.0, px.y, soften) - outline(px.x - 1.0, px.y, soften),
                  outline(px.x, px.y + 1.0, soften) - outline(px.x, px.y - 1.0, soften));
    float l = length(g);
    return l > 1e-5 ? g / l : vec2(0.0, look.w);
}

void main() {
    vec2 px = itemPos + qt_TexCoord0 * itemSize;
    float dist = outline(px.x, px.y, 0.0);
    // One screen pixel of antialiasing on the outline
    float cover = clamp(0.5 - dist * pixelRatio, 0.0, 1.0);
    if (cover <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    float hang = hangAt(px.y);
    float depth = max(-dist, 0.0);
    float width = mix(rimBar.x, rimPanel.x, hang);
    float edge = edgeAt(depth, width);
    float shift = look.x * shiftAt(edge, mix(rimBar.y, rimPanel.y, hang), mix(rimBar.z, rimPanel.z, hang));
    // Past the rim and its light nothing below uses the direction
    vec2 n = edge > 0.0 || depth < 6.0 ? outward(px, width) : vec2(0.0);

    float radius = mix(blurLimit.x, blurLimit.y, hang);
    float squeeze = edge > 0.0 ? squeezeAt(depth, width, mix(rimBar.y, rimPanel.y, hang), mix(rimBar.z, rimPanel.z, hang), look.x) : 1.0;
    vec2 at = kept(px, px + n * shift);
    vec3 color = frosted(at, radius, squeeze);
    float split = look.z * shift;
    if (split > 0.25) {
        color.r = frosted(kept(px, px + n * (shift - split)), radius, squeeze).r;
        color.b = frosted(kept(px, px + n * (shift + split)), radius, squeeze).b;
    }

    // The rim lightens on the side facing the light and darkens on the other
    float facing = dot(n, LIGHT);
    color = clamp(color + light.rgb * (0.2 * look.x * pow(edge, 4.0) * facing), 0.0, 1.0);

    // Its color, then the limit: what the surroundings ask for, which keeps
    // the picture's own shades, and then whatever is still past it
    color = tint.rgb + color * (1.0 - tint.a);
    float limit = mix(blurLimit.z, blurLimit.w, hang);
    vec3 around = textureLod(source, sourceUv(px), log2(AROUND * pixelRatio)).rgb;
    around = tint.rgb + around * (1.0 - tint.a);
    color = mix(color, ground.rgb, groundFor(around.r, around.g, around.b, limit));
    color = mix(color, ground.rgb, groundFor(color.r, color.g, color.b, limit));

    // The light on the outline, strongest where it faces the light, with a
    // fainter one on the far side
    float glint = 0.3 + 0.7 * pow(max(facing, 0.0), 2.0) + 0.45 * pow(max(-facing, 0.0), 3.0);
    color = mix(color, light.rgb, clamp(look.y * shineAt(depth) * glint, 0.0, 1.0));

    fragColor = vec4(color, 1.0) * (cover * qt_Opacity);
}
