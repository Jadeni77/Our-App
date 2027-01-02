import Foundation

/// The Metal that SceneKit splices into its own shaders.
///
/// Everything outdoors shares `sky`: the dome draws it, the sea reflects it and
/// distance fades into it, all by calling the same function with the same
/// numbers. That is why there is no seam at the horizon to hide.
enum Shaders {
    /// The names of `skyUniforms`' arguments. One list, because the shader text
    /// and the code that fills them in have to agree.
    static let airArguments = """
    float4 skySun;
    float4 skyZenith;
    float4 skyHorizon;
    float4 skyGlow;
    """

    static let skyArguments = airArguments + """

    float4 skyLit;
    float4 skyShade;
    float4 skyMoon;
    texture2d<float> skyNoise;
    """

    /// skySun: toward the sun, and how bright its disc is.
    /// skyZenith: colour overhead, and how starry.
    /// skyHorizon: colour at the edge, and the time in seconds.
    /// skyGlow: what the sun stains the sky, and sea level.
    /// skyLit / skyShade: clouds in light and in shadow; skyLit.w is cover.
    /// skyMoon: toward the moon, and how bright it is.
    static let sky = """
    constexpr sampler fsRepeat(filter::linear, mip_filter::linear, address::repeat);

    static float fsHash(float3 p) {
        p = fract(p * 0.3183099 + float3(0.71, 0.113, 0.419));
        p *= 17.0;
        return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
    }

    static float3 fsAir(float3 d, float4 sun, float4 zenith, float4 horizon, float4 glow) {
        float up = saturate(d.y);
        float low = pow(1.0 - up, 5.5);
        float3 c = mix(zenith.rgb, horizon.rgb, low);
        c = mix(c, (zenith.rgb + horizon.rgb) * 0.5, 0.35 * pow(1.0 - up, 2.2) * (1.0 - low));
        float toward = saturate(dot(d, sun.xyz));
        float2 flatSun = normalize(sun.xz + 1e-5), flatDir = normalize(d.xz + 1e-5);
        float side = saturate(dot(flatSun, flatDir) * 0.5 + 0.5);
        c += glow.rgb * (0.17 * pow(toward, 6.0) + 0.30 * pow(toward, 40.0) + 0.55 * pow(toward, 420.0));
        c += glow.rgb * 0.26 * pow(side, 4.0) * pow(1.0 - up, 9.0);
        c *= 1.0 - 0.28 * (1.0 - side) * low;
        return c;
    }

    static float4 fsClouds(float3 d, float4 sun, float4 horizon, float4 lit, float4 shade, float4 moon,
                           texture2d<float> noise) {
        float up = d.y + 0.045;
        if (up <= 0.0) { return float4(0.0); }
        float2 p = d.xz / (up + 0.10) * 0.115;
        float t = horizon.w;
        float2 drift = float2(0.0021, 0.0008) * t;
        float base = noise.sample(fsRepeat, p + drift).r;
        float fine = noise.sample(fsRepeat, p * 3.7 + drift * 2.6 + base * 0.07).r;
        float shape = base * 0.74 + fine * 0.30;
        float cover = lit.w;
        float density = smoothstep(1.0 - cover, 1.0 - cover + 0.34, shape);
        if (density <= 0.001) { return float4(0.0); }
        float2 toLight = normalize(sun.xz + moon.xz * 0.001 + 1e-5) * 0.030;
        float ahead = noise.sample(fsRepeat, p + drift + toLight).r * 0.74 + fine * 0.30;
        float thick = saturate((ahead - (1.0 - cover)) * 2.4);
        float3 c = mix(lit.rgb, shade.rgb, saturate(thick * 0.85 + density * 0.12));
        c += lit.rgb * 0.55 * pow(saturate(dot(d, sun.xyz)), 14.0) * (1.0 - thick);
        float fade = smoothstep(0.02, 0.24, up);
        return float4(c, density * fade * 0.94);
    }

    /// The Milky Way: a bright band with lanes of dust in it, right across the sky.
    /// Measured along itself and to either side, and not by where it is over the
    /// island: that would draw it out into streaks wherever it is low.
    ///
    /// Returns its colour, and how much of it there is.
    static float4 fsMilkyWay(float3 d, texture2d<float> noise) {
        const float3 pole = float3(0.5215, 0.4212, -0.7421), top = float3(-0.2422, 0.9070, 0.3446), level = float3(0.8182, 0.0, 0.5750);
        float off = dot(d, pole);
        if (abs(off) > 0.62) { return float4(0.0); }
        // It starts over where it is lowest, which is under the island.
        float2 at = float2(atan2(dot(d, level), dot(d, top)), off);
        off += (noise.sample(fsRepeat, float2(at.x * 0.31, 0.7)).r - 0.5) * 0.14;
        float wide = exp(-off * off * 22.0), core = exp(-off * off * 110.0);
        float cloudy = noise.sample(fsRepeat, at * 0.9 + 0.2).r * 0.55 + noise.sample(fsRepeat, at * 3.1).r * 0.45;
        float dust = noise.sample(fsRepeat, at * float2(0.8, 1.5) + 0.6).r * 0.55 + noise.sample(fsRepeat, at * 3.4 + 0.4).r * 0.45;
        float lane = smoothstep(0.38, 0.68, dust) * exp(-off * off * 120.0);
        float much = wide * mix(0.35, 1.0, smoothstep(0.30, 0.70, cloudy)) * (1.0 - 0.72 * lane);
        float3 hue = mix(float3(0.034, 0.042, 0.072), float3(0.082, 0.078, 0.094), core * (1.0 - lane));
        return float4(hue * much, much);
    }

    static float3 fsNightLights(float3 d, float4 zenith, float4 horizon, float4 moon, texture2d<float> noise) {
        float3 c = float3(0.0);
        float stars = zenith.w;
        if (stars > 0.01 && d.y > 0.0) {
            float4 band = fsMilkyWay(d, noise);
            for (int layer = 0; layer < 3; layer++) {
                float scale = layer == 0 ? 92.0 : layer == 1 ? 170.0 : 330.0;
                float3 p = d * scale;
                float3 cell = floor(p);
                float h = fsHash(cell);
                // The smallest are only in the Milky Way, which is made of them.
                float chance = layer == 0 ? 0.988 : layer == 1 ? 0.978 - 0.020 * band.w : 1.0 - 0.10 * band.w;
                if (h > chance) {
                    float3 centre = cell + 0.5 + (float3(fsHash(cell + 3.1), fsHash(cell + 7.7), fsHash(cell + 1.9)) - 0.5) * 0.5;
                    float r = length(p - centre);
                    float bright = (h - chance) / (1.0 - chance);
                    float twinkle = 0.72 + 0.28 * sin(horizon.w * (1.5 + bright * 3.0) + h * 900.0);
                    float3 tint = mix(float3(0.75, 0.85, 1.0), float3(1.0, 0.88, 0.72), fsHash(cell + 5.3));
                    c += tint * smoothstep(0.36, 0.0, r) * (0.18 + 1.5 * bright * bright) * twinkle * (layer < 2 ? 1.0 : 0.38);
                }
            }
            c += band.rgb;
            c *= stars * smoothstep(0.0, 0.16, d.y);
        }
        if (moon.w > 0.0) {
            float m = dot(d, moon.xyz);
            float disc = smoothstep(0.99955, 0.99965, m);
            float mark = noise.sample(fsRepeat, (d.xy - moon.xy) * 9.0 + 0.35).r;
            c = mix(c, float3(1.0, 0.97, 0.90) * (1.15 + 0.8 * mark), disc * moon.w);
            c += float3(0.16, 0.20, 0.30) * moon.w * (0.50 * pow(saturate(m), 340.0) + 0.12 * pow(saturate(m), 26.0));
        }
        return c;
    }

    /// What distance does to a colour: it becomes the sky behind it.
    static float3 fsDistance(float3 color, float3 world, float3 eye,
                             float4 sun, float4 zenith, float4 horizon, float4 glow) {
        float3 d = world - eye;
        float away = length(d);
        d /= max(away, 0.001);
        float thin = exp(-max(max(world.y, eye.y) - glow.w - 4.0, 0.0) * 0.010);
        float haze = 1.0 - exp(-pow(away / 560.0, 1.35) * thin);
        float3 behind = fsAir(normalize(float3(d.x, 0.035, d.z)), sun, zenith, horizon, glow);
        return mix(color, behind, haze * 0.94);
    }
    """

    static let dome = """
    #pragma arguments
    \(skyArguments)
    #pragma declaration
    \(sky)
    #pragma body
    float3 d = normalize((scn_frame.inverseViewTransform * float4(_surface.position, 0.0)).xyz);
    float3 c = fsAir(d, skySun, skyZenith, skyHorizon, skyGlow);
    c += fsNightLights(d, skyZenith, skyHorizon, skyMoon, skyNoise);
    float4 cloud = fsClouds(d, skySun, skyHorizon, skyLit, skyShade, skyMoon, skyNoise);
    c = mix(c, cloud.rgb, cloud.a);
    // Low down it is seen through more air, and is redder and easier to look at.
    float disc = smoothstep(0.99986, 0.99993, dot(d, skySun.xyz)) * smoothstep(-0.006, 0.0, d.y);
    float3 fire = mix(float3(3.6, 1.15, 0.28), float3(9.0, 8.0, 6.6), smoothstep(0.02, 0.35, skySun.y));
    c = mix(c, c + fire, disc * skySun.w * (1.0 - 0.75 * cloud.a));
    _output.color = float4(c, 1.0);
    """

    /// fires: see `Firelight.columns`.
    /// outdoorLook: x how bright white is at this hour, y how much light comes
    /// through from the other side.
    static let firelightArguments = """
    float4x4 fires;
    float4 outdoorLook;
    """

    /// The last thing that happens to every solid thing outdoors, once SceneKit has
    /// lit it by the sky: the light of the fires, then the air between here and
    /// there, so that the far side of the bay belongs to the same sky as the one
    /// above it.
    static let outdoors = lastOfAll()

    /// The same for the ground, and for the plain floor that is there instead of it where it lies so deep that nobody sees what it is like
    /// (`TerrainNode.unseen`). On its way down the ground turns into that, and so nobody can tell where it ends.
    ///
    /// deepLight: the light that falls on open ground, and how high the sea stands.
    static let seabed = lastOfAll("float4 deepLight;", """
    float fsUnder = deepLight.w - fsWorld.y;
    if (fsUnder > \(TerrainNode.unseen - 3)) {
        // Wet sand: a gleam, and its own colour as far as the light gets down to it and back.
        float3 fsDeep = deepLight.rgb * (0.0086 + float3(0.103, 0.073, 0.042) * exp(-fsUnder * \(swallowed)));
        _output.color.rgb = mix(_output.color.rgb, fsDeep, smoothstep(\(TerrainNode.unseen - 3), \(TerrainNode.unseen - 0.6), fsUnder));
    }
    """)

    /// How much of red, green and blue every metre of water takes. Red goes first.
    private static let swallowed = "float3(0.42, 0.13, 0.10)"

    private static func lastOfAll(_ arguments: String = "", _ first: String = "") -> String { """
    #pragma arguments
    \(airArguments)
    \(firelightArguments)
    \(arguments)
    #pragma declaration
    \(sky)
    \(firelight)
    #pragma body
    float3 fsWorld = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float3 fsEye = scn_frame.inverseViewTransform[3].xyz;
    \(first)
    float3 fsLit = fsByFire(fsWorld, normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz),
        normalize(fsEye - fsWorld), _surface.diffuse.rgb, _surface.roughness, outdoorLook.y, fires);
    // Whatever is wet mirrors a low sun, many times as bright as white: a hole in the picture
    // where there should be a gleam. A little brighter than white is as bright as it gets,
    // and on the way there it keeps its colour. Sand at noon is not nearly that bright.
    float3 fsSeen = fsFitted(_output.color.rgb, outdoorLook.x * 1.4);
    _output.color.rgb = fsDistance(fsWithFire(fsSeen, fsLit, outdoorLook.x), fsWorld, fsEye, skySun, skyZenith, skyHorizon, skyGlow);
    """ }

    /// A log that is not there yet: see `Outlines`. It is a little bigger than one that is, or the two would flicker.
    static let outlineShape = """
    #pragma body
    _geometry.position.xyz += _geometry.normal * 0.0025;
    """
    static let outline = """
    #pragma arguments
    float4 outlineLight;
    #pragma transparent
    #pragma body
    float fsFacing = abs(dot(normalize(_surface.normal), normalize(_surface.view)));
    float fsEdge = pow(1.0 - fsFacing, 1.6);
    float fsThere = mix(0.34, 0.97, saturate(fsEdge * 1.4));
    float3 fsColor = mix(outlineLight.rgb * 0.42, outlineLight.rgb, saturate(fsEdge * 2.2)) * outlineLight.w;
    _output.color = float4(fsColor * fsThere, fsThere);
    """

    /// Tilts a surface by what a normal map says, for meshes that carry no
    /// tangents: which way the picture runs is read off the pixels themselves.
    ///
    /// Metal counts pixels *down* the screen, so the two steps turn the other
    /// way round from the ones in the textbook, and taken as they come they
    /// make a dent of every bump.
    static let relief = """
    static float3 fsRelief(float3 n, float3 at, float2 uv, float2 lean) {
        float3 p1 = dfdx(at), p2 = dfdy(at);
        float2 u1 = dfdx(uv), u2 = dfdy(uv);
        float3 a = cross(p2, n), b = cross(n, p1);
        float3 t = a * u1.x + b * u2.x, v = a * u1.y + b * u2.y;
        float scale = rsqrt(max(max(dot(t, t), dot(v, v)), 1e-12)) * (dot(cross(p1, p2), n) < 0.0 ? -1.0 : 1.0);
        return normalize(n + (t * lean.x - v * lean.y) * scale);
    }
    """

    // MARK: - People

    static let personShape = """
    #pragma varyings
    float2 fsSkinUV;
    #pragma body
    out.fsSkinUV = _geometry.texcoords[0];
    """

    /// The same for a sack and its straps. Those have, besides, how much light gets to each
    /// place, and whether it is the brown of a strap.
    static let clothShape = """
    #pragma varyings
    float2 fsSkinUV;
    float3 fsDyed;
    #pragma body
    out.fsSkinUV = _geometry.texcoords[0];
    out.fsDyed = _geometry.texcoords[1].x * mix(float3(0.86, 0.84, 0.80), float3(0.44, 0.37, 0.30), _geometry.texcoords[1].y);
    """

    /// personLook: x is 1 for hair, which is cut out of its picture; y how high
    /// the water has been (in the world), and z how wet that still is.
    /// personSun: which way the sun is, or the moon.
    static let person = worn(paint: "personColor.sample(fsSkin, in.fsSkinUV)")
    static let cloth = worn(paint: "personColor.sample(fsSkin, in.fsSkinUV) * float4(in.fsDyed, 1.0)")

    private static func worn(paint: String) -> String { """
    #pragma arguments
    texture2d<float> personColor;
    texture2d<float> personShape;
    float4 personLook;
    float4 personSun;
    #pragma declaration
    \(relief)
    \(fold)
    #pragma body
    constexpr sampler fsSkin(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(4));
    float4 fsC = \(paint);
    float fsRough, fsHair;
    if (personLook.x > 0.5) {
        if (fsC.a < 0.42) { discard_fragment(); }
        // It stands up in strips, and any shine at all shows them for what they are.
        fsRough = fsHair = 1.0;
    } else {
        float3 fsK = personShape.sample(fsSkin, in.fsSkinUV).rgb;
        float fsBend = length(fwidth(normalize(_surface.normal)));
        _surface.normal = fsRelief(normalize(_surface.normal), _surface.position, in.fsSkinUV, fsK.rg * 2.0 - 1.0);
        fsRough = clamp(fsK.b, 0.30, 1.0);
        // The rest of it is painted on the head, and nothing else there is as matte.
        fsHair = smoothstep(0.94, 0.98, fsK.b);
        // On the dark back of somebody walking towards the sun, every hem was a bright
        // line. A shadow with a soft edge has holes where a surface is edge-on, and the sun
        // came through those. And a fold narrower than a dot of the picture is all sun in
        // one dot and has none in the next. Both are lit as what faces the camera is.
        float3 fsSun = (scn_frame.viewTransform * float4(personSun.xyz, 0.0)).xyz;
        float fsEdge = fsHem(_surface.normal, _surface.view, fsSun, scn_frame.viewTransform[1].xyz);
        float fsThin = smoothstep(0.5, 1.0, fsBend) * fsBehind(_surface.view, fsSun);
        _surface.normal = normalize(mix(_surface.normal, _surface.view, max(fsEdge, fsThin)));
    }
    // From as low as a morning sun even the most matte of surfaces throws the light back, and
    // as bright as it came. Hair as dark as his was grey with it. It is lit as if it looked
    // a little more at whoever looks at it.
    fsHair *= 1.0 - smoothstep(0.05, 0.2, dot(fsC.rgb, float3(0.30, 0.59, 0.11)));
    _surface.normal = normalize(normalize(_surface.normal) + _surface.view * 0.5 * fsHair);
    float fsHigh = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).y;
    float fsWet = smoothstep(personLook.y + 0.10, personLook.y - 0.06, fsHigh) * personLook.z;
    _surface.diffuse = float4(fsC.rgb * mix(1.0, 0.55, fsWet), 1.0);
    _surface.roughness = mix(fsRough, 0.25, fsWet * 0.8);
    _surface.metalness = 0.0;
    """
    }

    // MARK: - The sea

    /// How high the ground is there, in metres, as `Terrain.height` has it. `reach` is
    /// how many metres it is across the island, `tall` what white in the picture is.
    ///
    /// The picture has a dot for every point the ground is made of, and a dot has a
    /// width: half of the first one lies outside the island, and half of the last.
    /// Read from edge to edge, as it was, it is right in the middle and half a metre
    /// out at the rim. On the hillsides there the grass stood up to a metre too high.
    ///
    /// The sea asks as it moves its surface and again as it paints it. SceneKit makes
    /// one program of the two, and there it may only be said once.
    static let heights = """
    #ifndef FS_HEIGHT
    #define FS_HEIGHT
    static float fsHeight(texture2d<float> heights, float2 p, float reach, float tall) {
        constexpr sampler fsLevel(filter::linear, address::clamp_to_edge);
        float dots = heights.get_width();
        return heights.sample(fsLevel, (p / reach * (dots - 1.0) + 0.5) / dots, level(0)).r * tall;
    }
    #endif
    """

    /// The whole sea rises and falls by a hand's breadth, once in eleven seconds.
    static let breath = Swell.breath
    /// How far it stands above its level at this moment, as a shader works it out from
    /// what it calls the time.
    private static func tide(_ time: String) -> String { "\(Swell.tide) * sin(\(time) * \(breath))" }

    /// How steep it is there, both ways, and how high it stands: see `Swell`. And how much of its waves there is, for where they are too far off to be drawn.
    static let swell = """
    static float3 fsSwell(float2 at, float deep, float time, float much) {
        const float4 waves[\(Swell.waves.count)] = { \(Swell.waves.map { "float4(\($0.way.x), \($0.way.y), \($0.long), \($0.high))" }.joined(separator: ", ")) };
        float3 sum = float3(0.0);
        for (int i = 0; i < \(Swell.waves.count); i++) {
            float2 way = normalize(waves[i].xy);
            float k = 6.28318 / waves[i].z, phase = dot(way, at) * k + time * sqrt(9.8 * k) * \(Swell.pace), a = waves[i].w * saturate(deep / \(Swell.full)) * much;
            sum += float3(way * (a * k * cos(phase)), a * sin(phase));
        }
        sum.z += \(tide("time"));
        return sum;
    }
    """

    static let seaSwell = """
    #pragma arguments
    float4 swellShape;
    texture2d<float> swellFloor;
    #pragma varyings
    float2 fsSlope;
    float fsLift;
    #pragma declaration
    \(heights)
    \(swell)
    #pragma body
    float3 fsAt = (scn_node.modelTransform * float4(_geometry.position.xyz, 1.0)).xyz;
    float fsBottom = fsHeight(swellFloor, fsAt.xz, swellShape.x, swellShape.y);
    float3 fsSea = fsSwell(fsAt.xz, swellShape.z - fsBottom, swellShape.w, saturate(1.0 - length(_geometry.position.xz) / 420.0));
    _geometry.position.y += fsSea.z;
    out.fsSlope = fsSea.xy;
    out.fsLift = fsSea.z;
    """

    /// The rings on it, see `Ripples`: how steep they are there, both ways, and how much froth there is. A ring gets wider and lower, and there is more than one of
    /// them behind the first.
    static let rings = """
    static float3 fsRings(float2 at, float4x4 some, float4x4 more) {
        float3 sum = float3(0.0);
        for (int i = 0; i < \(Ripples.most); i++) {
            float4 ring = i < 4 ? some[i] : more[i - 4];
            if (ring.w <= 0.0) break;
            float2 off = at - ring.xy;
            float far = length(off), wide = mix(0.05, 0.10, sqrt(ring.w)) + 0.10 * ring.z, s = (far - 0.05 - 0.50 * ring.z) / wide;
            if (s > 2.5) continue;
            float last = 1.0 - smoothstep(0.6, 1.0, ring.z / \(Ripples.life));
            // Nobody would see those of something small if they were as much lower as it is smaller.
            sum.xy += off / max(far, 0.01) * (pow(ring.w, 0.35) * 0.70 * sin(s * 5.0) * exp(-s * s) * exp(-ring.z * 1.1) * smoothstep(0.0, 0.05, ring.z) * last);
            float round = far / (0.10 + 0.16 * ring.w + 0.18 * ring.z);
            sum.z = max(sum.z, saturate(ring.w * 1.5 - 0.35) * exp(-round * round) * exp(-ring.z * 1.3) * last);
        }
        return sum;
    }
    """

    /// How much of what is under so much water is to be seen through it by somebody who looks at it that steeply, and how much of a mirror the top of it is.
    static func clear(_ deep: String, _ steep: String) -> String { "exp(-\(deep) / max(\(steep), 0.10) * 0.24)" }
    static func mirror(_ facing: String) -> String { "min(0.02 + 0.98 * pow(1.0 - \(facing), 5.0), 0.90)" }

    static let sea = """
    #pragma transparent
    #pragma arguments
    \(skyArguments)
    \(firelightArguments)
    float4 seaShape;
    float4 seaLight;
    float4 seaKey;
    float4 seaKeyColor;
    float4x4 seaRings;
    float4x4 seaRingsToo;
    texture2d<float> seaFloor;
    texture2d<float> seaRipples;
    #pragma declaration
    \(sky)
    \(heights)
    \(firelight)
    \(rings)
    #pragma body
    float3 world = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float3 eye = scn_frame.inverseViewTransform[3].xyz;
    float3 toEye = eye - world;
    float away = length(toEye);
    float3 v = toEye / away;
    float t = seaShape.w;
    float2 p = world.xz;

    float2 r1 = seaRipples.sample(fsRepeat, p * 0.105 + t * float2(0.013, 0.006)).xy * 2.0 - 1.0;
    float2 r2 = seaRipples.sample(fsRepeat, p * 0.034 - t * float2(0.0042, -0.0035)).xy * 2.0 - 1.0;
    float2 r3 = seaRipples.sample(fsRepeat, p * 0.360 + t * float2(-0.028, 0.021)).xy * 2.0 - 1.0;
    float settle = 1.0 / (1.0 + away * 0.010);
    float3 rings = fsRings(p, seaRings, seaRingsToo);
    float2 slope = in.fsSlope + (r1 * 0.20 + r2 * 0.17) * (0.35 + 0.65 * settle) + r3 * 0.11 * settle * settle + rings.xy;
    float3 n = normalize(float3(-slope.x, 1.0, -slope.y));

    float2 uv = p / seaShape.x;
    float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
    float bottom = fsHeight(seaFloor, p, seaShape.x, seaShape.y) * inside;
    float deep = max(world.y - bottom, 0.0);
    // By how much that changes from one dot of the picture to the next.
    float fall = length(float2(dfdx(world.y - bottom), dfdy(world.y - bottom)));

    // Looking down through it: light goes in, colour comes back out.
    float3 shallow = float3(0.115, 0.560, 0.520), open = float3(0.006, 0.060, 0.105);
    float3 water = mix(shallow, open, 1.0 - exp(-deep * 0.30)), body = water * seaLight.rgb;
    float lift = saturate(in.fsLift * 2.2 + 0.25);
    body += shallow * seaLight.rgb * 0.22 * lift * saturate(dot(v, -float3(seaKey.x, 0.0, seaKey.z)) * 0.5 + 0.5) * saturate(deep * 0.4);
    // The side of a ring that is turned to the sun is lighter than the other one.
    body *= 1.0 + clamp(-dot(rings.xy, seaKey.xz) * 2.4, -0.5, 1.0);

    // Looking across it: it is a mirror of the sky.
    float facing = saturate(dot(n, v));
    float mirror = \(mirror("facing"));
    float3 r = reflect(-v, n);
    r.y = abs(r.y) + 0.015;
    r = normalize(r);
    float3 above = fsAir(r, skySun, skyZenith, skyHorizon, skyGlow);
    float4 cloud = fsClouds(r, skySun, skyHorizon, skyLit, skyShade, skyMoon, skyNoise);
    above = mix(above, cloud.rgb, cloud.a * 0.8);
    float sparkle = saturate(dot(r, seaKey.xyz));
    float3 glint = seaKeyColor.rgb * (2.6 * pow(sparkle, 420.0) + 0.24 * pow(sparkle, 46.0) * (0.4 + 0.6 * settle));

    // Foam is a net of bubbles: thick where the water runs up the sand or a wave
    // breaks, torn into threads behind that. `cover` is how much of the water is
    // under it. Out at sea only the tips of the waves are white.
    //
    // From afar none of that can be seen, and foam is a white line along the shore.
    float afar = smoothstep(4.0, 20.0, away);
    float cover = smoothstep(0.80, 0.96, r1.x * 0.5 + 0.5) * saturate(deep * 0.2) * settle * 0.30;
    if (deep < 2.3) {
        float bend = skyNoise.sample(fsRepeat, p * 0.011 + t * 0.0006, level(3.0)).r;
        float grain = skyNoise.sample(fsRepeat, p * 0.085 + t * 0.006, level(2.0)).g;
        float rush = 0.5 + 0.5 * cos(t * \(breath) + (bend - 0.5) * 2.4);
        float wash = exp(-deep / mix(0.06, 0.16, rush)) * mix(0.62, 0.90, rush);
        // At the very edge it is a lip without holes. Close by that is a few centimetres
        // of water; the further off the wider, in tongues, and never less than a dot.
        float tongue = smoothstep(0.30, 0.70, skyNoise.sample(fsRepeat, p * 0.13 - t * 0.004, level(1.0)).g);
        float wide = max(1.0 + clamp((away - 4.0) * 0.12, 0.0, 5.0) * (0.2 + 1.6 * tongue), min(fall * 22.0, 40.0));
        float lip = (1.0 - smoothstep(0.02, 0.06, deep / wide)) * mix(0.70, 1.0, max(rush, afar));
        cover = max(cover, max(wash, lip) * smoothstep(0.0, 0.03, deep));
        // Waves come in one behind the other, each with its front to the beach: white
        // there, and a trail of threads after it.
        float roll = fract(deep * 0.55 + t * 0.085 + bend * 0.45 + grain * 0.025);
        float breaks = (1.0 - smoothstep(0.9, 2.3, deep)) * smoothstep(0.02, 0.22, deep)
            * smoothstep(0.16, 0.46, skyNoise.sample(fsRepeat, p * 0.019 - t * 0.0021, level(2.0)).g);
        cover = max(cover, smoothstep(0.0, 0.012, roll) * max(exp(-roll * 18.0), 0.62 * exp(-roll * 7.0)) * breaks);
    }
    cover = max(cover, rings.z);
    float foam = 0.0, froth = 0.0;
    float2 q = (p + r1 * 0.16) * 0.42 + t * float2(0.007, -0.004), qx = dfdx(q), qy = dfdy(q);
    if (cover > 0.01) {
        float net = seaRipples.sample(fsRepeat, q, gradient2d(qx, qy)).b;
        net = mix(net, seaRipples.sample(fsRepeat, q * 3.7, gradient2d(qx * 3.7, qy * 3.7)).b, 0.22 * (1.0 - smoothstep(3.0, 9.0, away)));
        // Far off the net is finer than a dot, and what is left is how much of it there is.
        foam = saturate(0.5 + (net + cover - 1.0) / mix(0.34, 1.0, smoothstep(5.0, 70.0, away))) * saturate(cover * 7.0);
        // It has a thickness: lighter on the side of it that is turned to the sun. From
        // afar you see the tops of it, and they are all in the light.
        float relief = net - seaRipples.sample(fsRepeat, q + seaKey.xz * 0.008, gradient2d(qx, qy)).b;
        froth = mix((0.52 + 0.24 * net) * (1.0 + clamp(relief, -0.3, 0.3)), 0.92, afar);
    }

    // By how much water is looked through, and not by how deep it is: along
    // the surface even the shallows are solid colour.
    float clear = \(clear("deep", "v.y"));
    float alpha = saturate(1.0 - clear * (1.0 - mirror));
    float3 c = mix(body, above, mirror) + glint * smoothstep(0.02, 0.35, deep);
    float3 white = float3(0.98, 0.97, 0.95);
    c = mix(c, white * (seaLight.rgb * froth + 0.02), foam);
    // Foam is lit by a fire the way sand is. The rest of it is a mirror, in pieces.
    c = fsWithFire(c, fsByFire(world, n, v, mix(water * 0.3, white * 0.8, foam), mix(0.16, 0.7, foam), 0.0, fires), outdoorLook.x);
    alpha = max(alpha, foam);
    alpha *= smoothstep(0.0, 0.05, deep + 0.02);
    c = fsDistance(c, world, eye, skySun, skyZenith, skyHorizon, skyGlow);
    float far = smoothstep(600.0, 2400.0, away);
    c = mix(c, fsAir(normalize(float3(-v.x, 0.004, -v.z)), skySun, skyZenith, skyHorizon, skyGlow), far * 0.75);
    _output.color = float4(c * alpha, alpha);
    """

    // MARK: - A load of earth

    /// The lumps of it on their way: see `Spadeful`. Lying on the blade they are where they are. In the air they come apart and turn, and all of
    /// them fall together.
    /// fsThrow: metres a second as they leave the blade, and for how many seconds they have been in the air.
    /// fsFall: how much faster they fall every second, and how big all of it is.
    static let spadefulShape = """
    #pragma arguments
    float4 fsThrow;
    float4 fsFall;
    #pragma varyings
    float4 fsOn;
    float4 fsSide;
    #pragma declaration
    static float3 fsTurned(float3 p, float3 k, float a) { return p * cos(a) + cross(k, p) * sin(a) + k * dot(k, p) * (1.0 - cos(a)); }
    #pragma body
    float3 fsMiddle = float3(_geometry.texcoords[0], _geometry.texcoords[1].x);
    float fsN = _geometry.texcoords[1].y, fsT = fsThrow.w;
    float3 fsA = fract(sin(fsN * float3(12.99, 78.23, 37.72) + 0.5) * 437.58);
    float3 fsB = fract(sin(fsN * float3(39.35, 11.14, 83.16) + 1.5) * 437.58) * 2.0 - 1.0;
    float3 fsAxis = normalize(fsA - float3(0.49, 0.5, 0.51));
    float fsTurn = fsT * (2.0 + 9.0 * fsA.y);
    // The big ones come first, and hold their course.
    float fsWild = mix(0.06, 0.36, clamp(fsN / 19.0, 0.0, 1.0));
    // Where its picture is on it stays with it. And what lies deep in it, on the blade, has little of the sky.
    out.fsOn = float4(_geometry.position.xyz + fsB, fsN);
    out.fsSide = float4(_geometry.normal, mix(mix(0.45, 1.0, smoothstep(0.0, 0.06, _geometry.position.y)), 1.0, min(fsT * 5.0, 1.0)));
    float3 fsOwn = fsTurned(_geometry.position.xyz - fsMiddle, fsAxis, fsTurn);
    _geometry.position.xyz = (fsMiddle + (fsMiddle - float3(0.0, 0.04, 0.0)) * (2.0 * fsT) + fsOwn) * fsFall.w + fsB * (fsWild * fsT) + fsThrow.xyz * fsT + fsFall.xyz * (0.5 * fsT * fsT);
    _geometry.normal = fsTurned(_geometry.normal, fsAxis, fsTurn);
    """

    /// fsEarth: how much of it is sand, how far down it comes from, how much of what grew or lay there is still on it, and which picture that is.
    static let spadeful = """
    #pragma arguments
    texture2d_array<float> gColors;
    float4 fsEarth;
    #pragma declaration
    \(soil)
    #pragma body
    float3 fsWay = abs(in.fsSide.xyz);
    float2 fsSpot = fsWay.y > max(fsWay.x, fsWay.z) ? in.fsOn.xz : fsWay.x > fsWay.z ? in.fsOn.zy : in.fsOn.xy;
    float3 fsColor = fsSoil(gColors, gColors.sample(gRepeat, fsSpot, 4).rgb, fsSpot, fsEarth.y, fsEarth.x);
    // The top of the ground is the top of some of the lumps, and here and there it has come off.
    float fsTop = fsEarth.z * smoothstep(0.35, 0.6, in.fsSide.y) * step(fract(in.fsOn.w * 0.618), 0.62);
    float3 fsGrown = gColors.sample(gRepeat, fsSpot * 0.6, uint(fsEarth.w)).rgb;
    fsColor = mix(fsColor, fsGrown * float3(0.44, 0.58, 0.28), fsTop * smoothstep(0.06, 0.12, dot(fsGrown, float3(0.3, 0.55, 0.15))));
    // More of a lump is in the shade than of the ground that it comes from, and it is to be the same earth all the same.
    _surface.diffuse = float4(fsColor * (in.fsSide.w * 1.35), 1.0);
    _surface.roughness = 0.95;
    _surface.metalness = 0.0;
    """

    // MARK: - The ground

    /// What the ground's mesh says about ground that somebody has been at, on its way to `ground`: see `TerrainMeshBuilder.Mesh`.
    /// fsDug: x whether they have, y how much of the sky there is, z the y of the normal that it had before, w metres higher than it was.
    static let groundShape = """
    #pragma varyings
    float4 fsDug;
    #pragma body
    out.fsDug = float4(_geometry.texcoords[0], _geometry.texcoords[1]);
    """

    /// Earth as somebody digs it up, in the ground and on a spade. `once` is what its picture shows there, `low` how far down it comes from, 0 to 1,
    /// and `sand` how much of it is sand.
    private static let soil = """
    constexpr sampler gRepeat(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
    static float3 fsSoil(texture2d_array<float> colors, float3 once, float2 p, float low, float sand) {
        // The same picture again, large, or it is the same lumps every two metres.
        float3 soil = once * mix(float3(1.0), colors.sample(gRepeat, p * 0.19 + 0.3, 4).rgb * 3.6, 0.35);
        // As it comes it is orange where only the sky lights it.
        soil = mix(soil, dot(soil, float3(0.3, 0.55, 0.15)) * float3(1.10, 0.98, 0.84), 0.4);
        // What grew there has made the top of it dark. Farther down it is lighter.
        soil *= mix(float3(1.19, 1.06, 0.93), float3(1.62, 1.35, 1.03), low);
        // Under the sand of a beach there is sand, and that is damp.
        return mix(soil, colors.sample(gRepeat, p * 0.36, 0).rgb * float3(0.62, 0.55, 0.46), sand);
    }
    """

    static let ground = """
    #pragma arguments
    texture2d_array<float> gColors;
    texture2d_array<float> gShapes;
    texture2d<float> gCover;
    texture2d<float> gNoise;
    texture2d<float> gHeights;
    float4 gShape;
    float4 gSun;
    float4x4 gFloors;
    #pragma declaration
    \(heights)
    \(floors)
    \(soil)
    constexpr sampler gClamp(filter::linear, address::clamp_to_edge);
    struct FsLayer { float3 color; float3 normal; float rough; };
    static FsLayer fsLayer(texture2d_array<float> colors, texture2d_array<float> shapes, uint which, float2 uv) {
        FsLayer l;
        l.color = colors.sample(gRepeat, uv, which).rgb;
        float3 k = shapes.sample(gRepeat, uv, which).rgb;
        l.normal = float3(k.rg * 2.0 - 1.0, 1.0);
        l.rough = k.b;
        return l;
    }
    // Seen along x, y or z: where on a picture a place is, and which way a dent in it leans.
    // A picture's own up is against the way its texture coordinates run.
    static float2 fsOnto(float3 p, int axis) { return axis == 0 ? p.zy : axis == 1 ? p.xz : p.xy; }
    static float3 fsDent(float2 k, int axis) {
        return axis == 0 ? float3(0.0, -k.y, k.x) : axis == 1 ? float3(k.x, 0.0, -k.y) : float3(k.x, -k.y, 0.0);
    }
    #pragma body
    float3 world = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float3 up = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
    float2 p = world.xz;
    float above = world.y - gShape.y;
    float t = gShape.w;
    float3 cover = gCover.sample(gClamp, p / gShape.x).rgb;
    float3 broad = gNoise.sample(gRepeat, p * 0.0113).rgb;
    float3 mid = gNoise.sample(gRepeat, p * 0.071).rgb;
    float steep = 1.0 - up.y;
    // How much of it is bare earth. Turf tears, and so that is no line from one point where they can have dug to the next.
    float earth = 0.0;
    if (in.fsDug.x > 0.0) {
        float torn = in.fsDug.x + (gNoise.sample(gRepeat, p * 0.43).r - 0.5) * 0.7 + (gNoise.sample(gRepeat, p * 1.3).g - 0.5) * 0.5;
        // It does not hold on where the ground is steeper than it was.
        torn += smoothstep(0.03, 0.16, in.fsDug.z - up.y) * 0.45;
        earth = smoothstep(0.42, 0.60, torn);
    }

    float sand = smoothstep(\(GroundCover.sand.none), \(GroundCover.sand.all), above + (mid.r - 0.5) * 1.5 + (broad.r - 0.5) * 1.2);
    float rock = smoothstep(\(GroundCover.rock.none), \(GroundCover.rock.all), steep + (mid.g - 0.5) * 0.16 + (cover.g - 0.5) * \(GroundCover.bare));
    float wood = smoothstep(\(GroundCover.wood.none), \(GroundCover.wood.all), cover.r + (mid.r - 0.5) * 0.55) * (1.0 - sand);
    // On the floor of a shelter there are leaves whatever the ground is. They are as dry as it is there, and it is dark under the roof.
    float dry = 0.0, dim = 0.0;
    if (gFloors[3].w > 0.0) {
        float off = fsOffFloors(p, gFloors) + (gNoise.sample(gRepeat, p * 0.53).r - 0.5) * 0.5;
        dry = smoothstep(0.14, -0.06, off);
        dim = smoothstep(0.05, -0.55, off);
        sand *= 1.0 - dry;
        wood = mix(wood, 1.0, dry);
    }
    // Grass thins out into sand and into leaves. Rock ends.
    rock = smoothstep(0.3, 0.7, rock);
    sand *= 1.0 - rock;

    float3 color = float3(0.0);
    float2 lean = float2(0.0);
    float rough = 0.0;
    float grass = (1.0 - sand) * (1.0 - wood) * (1.0 - rock);
    wood *= 1.0 - rock;

    // On the floor of a shelter there are leaves, on earth as on everything.
    earth *= 1.0 - dry;
    if (earth > 0.01) {
        FsLayer l = fsLayer(gColors, gShapes, 4, p * 0.5);
        color += fsSoil(gColors, l.color, p, smoothstep(0.12, 0.5, -in.fsDug.w), sand) * earth;
        lean += l.normal.xy * mix(1.5, 0.7, sand) * earth;
        rough += mix(l.rough, 0.95, 0.4) * earth;
        sand *= 1.0 - earth;
        grass *= 1.0 - earth;
        wood *= 1.0 - earth;
        rock *= 1.0 - earth;
    }
    if (sand > 0.01) {
        FsLayer l = fsLayer(gColors, gShapes, 0, p * 0.36);
        float2 dune = gNoise.sample(gRepeat, p * 0.055 + 0.3).rg - 0.5;
        float ripple = sin(p.x * 5.2 + p.y * 1.4 + dune.x * 14.0) * smoothstep(0.1, 0.5, above) * 0.035;
        color += l.color * float3(1.04, 0.96, 0.84) * sand;
        lean += (l.normal.xy * 0.55 + dune * 0.10 + float2(ripple, ripple * 0.27)) * sand;
        rough += mix(l.rough, 0.95, 0.5) * sand;
    }
    if (grass > 0.01) {
        FsLayer l = fsLayer(gColors, gShapes, 1, p * 0.30);
        float3 far = gColors.sample(gRepeat, p * 0.047, 1).rgb;
        float3 c = l.color * mix(float3(1.0), far * 2.3, 0.45);
        c *= mix(float3(0.46, 0.68, 0.34), float3(0.80, 0.84, 0.44), broad.r);
        color += c * grass;
        lean += l.normal.xy * 0.9 * grass;
        rough += mix(l.rough, 0.95, 0.4) * grass;
    }
    if (wood > 0.01) {
        FsLayer l = fsLayer(gColors, gShapes, 2, p * 0.33);
        float grey = dot(l.color, float3(0.3, 0.55, 0.15));
        float3 litter = mix(l.color, float3(grey) * float3(1.12, 0.98, 0.74), 0.55);
        litter *= mix(float3(0.58, 0.64, 0.46), float3(0.84, 0.80, 0.60), broad.g);
        if (dry > 0.01) {
            // The same picture, smaller: its leaves are the brighter part of it. They have been lying there for a while.
            float leaf = smoothstep(0.055, 0.17, dot(gColors.sample(gRepeat, p * 0.55 + 0.37, 2).rgb, float3(0.3, 0.55, 0.15)));
            float3 fallen = mix(float3(0.050, 0.031, 0.017), mix(float3(0.24, 0.125, 0.042), float3(0.30, 0.205, 0.085), mid.b), leaf);
            litter = mix(litter, fallen * mix(1.0, 0.62, dim), dry);
        }
        color += litter * mix(1.0, 0.80, smoothstep(0.45, 0.85, cover.r)) * wood;
        lean += l.normal.xy * wood;
        rough += l.rough * wood;
    }
    float3 side = float3(0.0);
    if (rock > 0.01) {
        // Cliffs are painted from the side; from above they would smear. In between there are
        // two or three sides to choose from, and every place takes one: all of them on top of
        // each other are a smear as well. Where one gives way to the next is up to a noise and
        // to whose stones are the brighter there, so that it is no line.
        const float3 grey = float3(0.3, 0.55, 0.15);
        const float size = 0.135;
        // Which side it is on is how the ground lies within a step. `up` is smoothed over twice
        // that, for the light, and by that the rock at the bottom of a gully is drawn out into
        // stripes. By each flat piece of ground for itself, there are seams.
        //
        // How small a picture to read from, the chip works out from the dots beside this one.
        // Some of them may not read it at all; but that is only where it no longer counts.
        float2 east = float2(0.25, 0.0), south = east.yx;
        float3 lie = float3(fsHeight(gHeights, p - east, gShape.x, gShape.z) - fsHeight(gHeights, p + east, gShape.x, gShape.z), 2.0 * east.x,
                            fsHeight(gHeights, p - south, gShape.x, gShape.z) - fsHeight(gHeights, p + south, gShape.x, gShape.z));
        float3 facing = pow(abs(normalize(lie)), float3(4.0));
        facing /= facing.x + facing.y + facing.z;
        float2 fine = gNoise.sample(gRepeat, (p + world.y * float2(0.73, 0.41)) * 0.31).rg - 0.5;
        float3 tie = float3(fine.x, -fine.x, fine.y), tall = float3(-1.0);
        float3 stones[3];
        float2 at[3];
        for (int i = 0; i < 3; i++) {
            stones[i] = float3(0.0);
            // Each from a place of its own, or two of them show the same stones back to front.
            at[i] = fsOnto(world, i) * size + float2(0.31, 0.57) * float(i) + broad.r * 0.2;
            if (facing[i] < 0.08) { continue; }
            stones[i] = gColors.sample(gRepeat, at[i], 3).rgb;
            tall[i] = facing[i] + (tie[i] * 0.6 + dot(stones[i], grey) * 0.7) * smoothstep(0.08, 0.3, facing[i]);
        }
        float3 share = max(tall - (max(tall.x, max(tall.y, tall.z)) - 0.12), 0.0);
        share /= share.x + share.y + share.z;
        float3 stone = stones[0] * share.x + stones[1] * share.y + stones[2] * share.z;
        for (int i = 0; i < 3; i++) {
            if (share[i] <= 0.0) { continue; }
            side += fsDent(gShapes.sample(gRepeat, at[i], 3).rg * 2.0 - 1.0, i) * share[i];
        }
        // From close by there is grain in it: the same picture again, small, for how much
        // lighter or darker it is than that picture usually is.
        int face = share.x > share.y && share.x > share.z ? 0 : share.y > share.z ? 1 : 2;
        float grain = smoothstep(14.0, 3.0, length(_surface.position)) * saturate(share[face] * 2.0 - 1.0);
        if (grain > 0.01) {
            const float small = 0.61, usual = 0.347;
            float2 spot = fsOnto(world, face) * small + float2(0.17, 0.43) * float(face);
            stone *= mix(1.0, dot(gColors.sample(gRepeat, spot, 3).rgb, grey) / usual, grain * 0.55);
            side += fsDent(gShapes.sample(gRepeat, spot, 3).rg * 2.0 - 1.0, face) * grain * 0.7;
        }
        side *= 0.95 * rock;
        float strata = 0.86 + 0.26 * gNoise.sample(gRepeat, float2(world.y * 0.13, p.x * 0.006 + p.y * 0.006)).r;
        stone *= strata * mix(float3(0.60, 0.58, 0.56), float3(0.86, 0.80, 0.72), broad.b);
        float moss = smoothstep(0.45, 0.75, up.y + (mid.r - 0.5) * 0.7) * smoothstep(2.0, 6.0, above);
        stone = mix(stone, stone * float3(0.56, 0.66, 0.34), moss * 0.75);
        float splash = smoothstep(2.4, 0.4, above + (mid.g - 0.5));
        stone *= mix(1.0, 0.42, splash);
        color += stone * rock;
        // Dry, it does not shine. As smooth as its picture says, a whole slope of it was
        // plain white with the sun ahead.
        rough += mix(1.0, 0.70, splash) * rock;
    }

    color *= 0.84 + 0.34 * broad.r;
    // Down in a hole there is less of the sky.
    color *= mix(1.0, pow(saturate(in.fsDug.y), 1.2), saturate(in.fsDug.x * 2.0));
    // Damp in the gullies, wet where the last wave reached.
    float deep = \(tide("t")) - above;
    float swash = 1.0 - smoothstep(0.10, 0.62, (mid.g - 0.5) * 0.25 - deep);
    float damp = max(swash, cover.b * 0.45 * (1.0 - sand));
    color *= mix(1.0, 0.50, damp);
    rough = mix(rough, 0.42, swash * 0.85);
    if (deep > 0.0) {
        // Under water the colours go, and light swims.
        color *= exp(-deep * \(swallowed));
        float w1 = gNoise.sample(gRepeat, p * 0.16 + t * float2(0.012, 0.008)).b;
        float w2 = gNoise.sample(gRepeat, p * 0.19 - t * float2(0.009, 0.013)).b;
        float net = pow(min(w1, w2), 5.0) * 2.2;
        // However many of the lines meet in one place, it is sand with light on it.
        net = net / (1.0 + net * 0.9) * exp(-deep * 0.35) * smoothstep(0.0, 0.5, deep);
        color += color * net * gSun.w;
        // From here on it is the water that shines and not the sand.
        rough = mix(rough, 0.9, smoothstep(0.0, 0.06, deep));
    }

    float3 n = normalize(up + float3(lean.x, 0.0, -lean.y) + side);
    _surface.diffuse = float4(color, 1.0);
    _surface.roughness = clamp(rough, 0.06, 1.0);
    _surface.metalness = 0.0;
    _surface.normal = normalize((scn_frame.viewTransform * float4(n, 0.0)).xyz);
    """
}
