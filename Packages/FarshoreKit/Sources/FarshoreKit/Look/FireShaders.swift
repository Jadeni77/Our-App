import Foundation

/// The Metal for a fire: what burns, the flames, what flies off them, the glow of
/// the air round them, and the smoke that says from across the island where camp is.
///
/// fireClock: seconds, how strongly it burns, how bright that has to be to be
/// seen at this hour, and the wind.
/// fireEye: the camera, and how dark it is, from 0 to 1.
///
/// One that has just been lit is drawn small, one that runs out smaller and smaller, and how
/// small is how far it has got. And what burns has been burning for as long as it is deeper than
/// it is wide: see `CampfireNode` and `BurningLog`.
extension Shaders {
    private static let howBig = "length(scn_node.modelTransform[1].xyz)"
    private static let howBurnt = "saturate((length(scn_node.modelTransform[2].xyz) / length(scn_node.modelTransform[0].xyz) - 1.0) * 50.0)"
    private static let fireArguments = """
    float4 fireClock;
    float4 fireEye;
    """

    /// Burnt where the mesh says it is hot: black, cracked into lumps, and with ash on them. Where it
    /// is hottest it glows, in the cracks first and foremost, and that is there sooner than the wood
    /// is black. Once it is out there is only the ash.
    ///
    /// fireLumps: how many lumps there are to its picture, across and along, how wide the cracks are
    /// between them, and how much of it is ash where it is not so hot. Stone does not crack.
    static let charred = charred(burnt: howBurnt, big: howBig, lumps: "fireLumps.xy")

    /// The same for a log that lies on it. How hot that is, is how much higher than wide it is drawn, and where it was cut its
    /// picture is much smaller: there `fireLumps` has a number of its own for that.
    static let charredLog = charred(burnt: "1.0", big: "mix(\(CampfireNode.embers), \(CampfireNode.sunk), saturate((length(scn_node.modelTransform[1].xyz) / length(scn_node.modelTransform[0].xyz) - 1.0) * 50.0))",
                                    lumps: "mix(fireLumps.x, fireLumps.y, fsFresh)")

    /// How much is left of the thickness of half a log so far out from the middle of it, `whole` as long, when that much of it
    /// has burnt: see `BurningLog.Half`.
    static let eaten = """
    static float fsEaten(float far, float whole, float gone) {
        float end = (whole + \(BurningLog.Half.point)) * gone - \(BurningLog.Half.point);
        return smoothstep(end, end + \(BurningLog.Half.point), far) * (1.0 - \(BurningLog.Half.thins) * gone);
    }
    """

    /// For a log on a fire: thinner where it has burnt, and black there. It is hottest where there is least left of it, and on
    /// its under side.
    static let burningShape = """
    #pragma varyings
    \(plantVaryings)
    #pragma declaration
    \(eaten)
    #pragma body
    float2 fsPack = _geometry.texcoords[1];
    float fsSheet = floor(fsPack.x * 0.5), fsSize = length(scn_node.modelTransform[0].xyz), fsGone = saturate((length(scn_node.modelTransform[2].xyz) / fsSize - 1.0) * 50.0);
    float fsFar = abs(_geometry.position.x) * fsSize, fsWhole = _geometry.texcoords[2].x * fsSize, fsLeft = fsEaten(fsFar, fsWhole, fsGone);
    // Where it gets thinner its bark no longer looks straight out.
    float fsSteep = (fsEaten(fsFar + 0.01, fsWhole, fsGone) - fsEaten(fsFar - 0.01, fsWhole, fsGone)) / 0.02;
    float3 fsN = _geometry.normal;
    fsN.x -= sign(_geometry.position.x) * fsSteep * length(_geometry.position.yz) * fsSize * length(fsN.yz);
    _geometry.normal = normalize(fsN);
    _geometry.position.yz *= fsLeft;
    out.fsOut = normalize((scn_node.modelTransform * float4(_geometry.normal, 0.0)).xyz);
    float fsBlack = -0.12 + (fsWhole + 0.3) * (1.0 - exp(-5.0 * fsGone));
    fsBlack = 1.0 - smoothstep(fsBlack - 0.15, fsBlack + 0.15, fsFar);
    out.fsUV = float3(_geometry.texcoords[0], fsSheet);
    out.fsLook = float4(fsPack.x - 2.0 * fsSheet, fsPack.y, 1.0, fsBlack * (0.70 + 0.32 * (1.0 - smoothstep(0.25, 0.85, fsLeft)) + 0.12 * saturate(-out.fsOut.y)));
    out.fsFrom = float4(0.0);
    out.fsLine = float3(0.0);
    """

    private static func charred(burnt: String, big: String, lumps: String) -> String { """
    #pragma arguments
    \(solidArguments)
    float4 fireClock;
    float4 fireLumps;
    texture2d<float> fireNoise;
    #pragma declaration
    \(solidWorkings)
    /// How far it is from the next crack, and a number of its own for each lump.
    static float2 fsLump(float2 at) {
        float2 cell = floor(at);
        float near = 9.0, next = 9.0, own = 0.0;
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                float2 key = cell + float2(i, j);
                uint2 q = uint2(int2(key));
                uint n = q.x * 374761393u + q.y * 668265263u;
                n = (n ^ (n >> 13)) * 1274126177u;
                n ^= n >> 16;
                float3 rolls = float3(n & 1023u, (n >> 10) & 1023u, (n >> 20) & 1023u) / 1023.0;
                float2 to = key + 0.08 + 0.84 * rolls.xy - at;
                float away = dot(to, to);
                if (away < near) { next = near; near = away; own = rolls.z; } else if (away < next) { next = away; }
            }
        }
        return float2(sqrt(next) - sqrt(near), own);
    }
    #pragma body
    \(solidBody)
    float fsHot = in.fsLook.w, fsBurnt = \(burnt), fsBig = \(big);
    float fsSoot = smoothstep(0.02, 0.70, fsHot) * fsBurnt;
    _surface.roughness = mix(_surface.roughness, 0.95, fsSoot);
    float3 fsChar = float3(0.014, 0.012, 0.011);
    float2 fsAlong = in.fsUV.xy * \(lumps);
    // From far off a lump is smaller than a dot of the screen, and all of them are one glow.
    float fsFar = max(length(dfdx(fsAlong)), length(dfdy(fsAlong)));
    if (fireLumps.x > 0.0) {
        float3 fsBroad = fireNoise.sample(fsHard, fsAlong * 0.045).rgb, fsFine = fireNoise.sample(fsHard, fsAlong * 0.13).rgb;
        float2 fsIs = fsLump(fsAlong + (float2(fsBroad.g, fsFine.r) - 0.5) * 1.1);
        // In the heat all of it is coals. Farther out there is one here and there, in pale ash first
        // and then on ground that is only black.
        float fsCoal = smoothstep(0.42, 0.72, fsIs.y + (fsHot - 0.60) * 1.7 + 1.0 - fireLumps.w);
        float fsCrack = mix(1.0 - smoothstep(0.02, fireLumps.z * (0.5 + fsBroad.r) + 0.5 * fsFar, fsIs.x), 0.30, smoothstep(0.4, 1.2, fsFar)) * fsCoal;
        float fsLit = smoothstep(\(CampfireNode.embers), \(CampfireNode.sunk), fsBig);
        float fsFilm = (1.0 - fsCrack) * smoothstep(0.0, 0.8, fsUp.y) * smoothstep(0.42, 0.75, fsFine.g) * mix(0.95, 0.45, fsLit);
        float3 fsPale = float3(0.20, 0.19, 0.18) * (0.35 + 0.7 * fsFine.g + 1.3 * fsGrey);
        float fsAsh = smoothstep(0.45, 1.05, fsFine.g * 0.3 + fsBroad.r * 0.7 + (fsHot - 0.45) * 0.9 + 0.25 * (1.0 - fsLit));
        float3 fsBed = mix(float3(0.032, 0.027, 0.023) * (0.6 + 2.0 * fsGrey), fsPale, fsAsh);
        fsChar = mix(fsBed, mix(fsChar * (1.6 - fsCrack), fsPale * 1.3, fsFilm), fsCoal);
        float fsPulse = 0.62 + 0.38 * sin(fireClock.x * 1.9 + fsWhere.x * 9.0 + fsWhere.z * 5.0) * sin(fireClock.x * 1.1 + fsWhere.z * 11.0);
        float fsWarm = smoothstep(0.55, 1.0, fsHot) * smoothstep(0.0, 0.25, fsBurnt) * fsLit * fsPulse * (0.35 + 1.1 * smoothstep(0.30, 0.75, fsBroad.r));
        fsWarm *= max(fsCrack, 0.50 * smoothstep(0.70, 0.95, fsIs.y) * fsCoal);
        float3 fsGlow = float3(1.15, 0.060, 0.004) * fsWarm + float3(1.35, 0.52, 0.040) * fsWarm * fsWarm + float3(0.50, 0.55, 0.16) * pow(fsWarm, 4.0);
        _surface.emission = float4(fsGlow * fireClock.y * fireClock.z, 1.0);
    }
    _surface.diffuse = float4(mix(_surface.diffuse.rgb, fsChar, fsSoot * 0.95), 1.0);
    """
    }

    /// A card to each tongue. The mesh says where its foot is; texcoord 0 is
    /// the corner, texcoord 1 how wide and how tall, and the normal carries a
    /// number of its own.
    static let flameShape = """
    #pragma arguments
    \(fireArguments)
    #pragma varyings
    float3 fsTongue;
    #pragma body
    float3 fsFoot = (scn_node.modelTransform * float4(_geometry.position.xyz, 1.0)).xyz;
    float fsBig = \(howBig), fsSeed = _geometry.normal.x, fsT = fireClock.x;
    float2 fsCorner = _geometry.texcoords[0], fsSize = _geometry.texcoords[1] * fsBig;
    float2 fsTo = normalize(fireEye.xz - fsFoot.xz + 1e-4);
    float3 fsRight = float3(fsTo.y, 0.0, -fsTo.x);
    float fsLeap = 0.86 + 0.17 * sin(fsT * 6.7 + fsSeed * 40.0) + 0.12 * sin(fsT * 11.3 + fsSeed * 71.0);
    float3 fsAt = fsFoot + fsRight * (fsCorner.x * fsSize.x) + float3(0.0, fsCorner.y * fsSize.y * fsLeap * fireClock.y, 0.0);
    fsAt.xz += float2(0.86, -0.51) * (fsCorner.y * fsCorner.y * 0.10 * fsBig * fireClock.w * (1.0 + 0.6 * sin(fsT * 1.3)));
    out.fsTongue = float3(fsCorner.x * 2.0, fsCorner.y, fsSeed);
    _geometry.position.xyz = (scn_node.inverseModelTransform * float4(fsAt, 1.0)).xyz;
    """

    static let flame = """
    #pragma transparent
    #pragma arguments
    float4 fireClock;
    texture2d<float> fireNoise;
    #pragma body
    constexpr sampler fsLick(filter::linear, mip_filter::linear, address::repeat);
    float2 fsQ = in.fsTongue.xy;
    float fsSeed = in.fsTongue.z, fsT = fireClock.x;
    float fsBig = fireNoise.sample(fsLick, float2(fsQ.x * 0.10 + fsSeed, fsQ.y * 0.16 - fsT * 0.34 + fsSeed * 3.7)).r;
    float fsFine = fireNoise.sample(fsLick, float2(fsQ.x * 0.26 - fsSeed, fsQ.y * 0.38 - fsT * 0.80 + fsSeed)).g;
    float fsUp = fsQ.y;
    float fsSway = ((fsBig - 0.5) * 1.25 + (fsFine - 0.5) * 0.55) * fsUp;
    float fsWide = mix(0.78, 0.24, fsUp) * (0.70 + 0.30 * smoothstep(0.0, 0.16, fsUp));
    float fsBody = saturate(1.0 - abs(fsQ.x + fsSway) / fsWide);
    float fsTorn = (fsFine * 0.80 + fsBig * 0.55) * smoothstep(0.10, 0.95, fsUp) * 1.15 + smoothstep(0.55, 1.0, fsUp) * 0.35;
    float fsF = saturate(fsBody * 1.35 - fsTorn) * smoothstep(0.0, 0.10, fsUp);
    // Out before the edge of the card, or a tall one is cut off straight.
    fsF *= (1.0 - smoothstep(0.76, 0.98, fsUp)) * (1.0 - smoothstep(0.82, 0.98, abs(fsQ.x)));
    float3 fsC = mix(float3(1.10, 0.085, 0.004), float3(1.75, 0.47, 0.040), smoothstep(0.03, 0.42, fsF));
    fsC = mix(fsC, float3(2.05, 1.10, 0.26), smoothstep(0.42, 1.0, fsF) * (1.0 - 0.75 * fsUp));
    float fsA = smoothstep(0.0, 0.40, fsF);
    _output.color = float4(fsC * fsA * fireClock.z, fsA * 0.72);
    """

    /// Sparks go up, wander, and go out.
    static let sparkShape = """
    #pragma arguments
    \(fireArguments)
    #pragma varyings
    float3 fsSpark;
    #pragma body
    float3 fsFoot = scn_node.modelTransform[3].xyz;
    float2 fsCorner = _geometry.texcoords[0];
    float3 fsSeed = _geometry.normal;
    float fsT = fireClock.x;
    float fsLife = fract(fsT * (0.22 + 0.30 * fsSeed.x) + fsSeed.y * 7.0);
    float fsRise = 0.20 + fsLife * (1.3 + 1.9 * fsSeed.z);
    float fsRound = fsSeed.y * 40.0 + fsLife * (3.0 + 5.0 * fsSeed.x);
    float3 fsUp = float3(sin(fsRound) * (0.10 + 0.24 * fsLife), fsRise, cos(fsRound * 1.3) * (0.10 + 0.24 * fsLife));
    fsUp.xz += float2(0.86, -0.51) * fsLife * fsLife * 0.7 * fireClock.w;
    float3 fsAt = fsFoot + fsUp * \(howBig);
    float fsSize = 0.011 * (1.0 - fsLife * 0.6) * step(fsSeed.z, 0.25 + 0.75 * fireClock.y);
    float3 fsRight = scn_frame.inverseViewTransform[0].xyz, fsOver = scn_frame.inverseViewTransform[1].xyz;
    fsAt += (fsRight * fsCorner.x + fsOver * fsCorner.y) * fsSize;
    out.fsSpark = float3(fsCorner, 1.0 - fsLife);
    _geometry.position.xyz = (scn_node.inverseModelTransform * float4(fsAt, 1.0)).xyz;
    """

    static let spark = """
    #pragma transparent
    #pragma arguments
    float4 fireClock;
    #pragma body
    float fsGlow = smoothstep(1.0, 0.0, length(in.fsSpark.xy)) * in.fsSpark.z * in.fsSpark.z;
    _output.color = float4(float3(3.4, 1.05, 0.18) * fsGlow * fireClock.z, 0.0);
    """

    /// The damp in the air, lit up. One card that always faces the camera, with the
    /// middle of the flames in the middle of it.
    ///
    /// It is let out as the camera comes near. From inside it would be a fog, over
    /// everything there is to see.
    static let glowShape = """
    #pragma arguments
    \(fireArguments)
    #pragma varyings
    float4 fsHalo;
    #pragma body
    float3 fsFoot = scn_node.modelTransform[3].xyz, fsHeart = fsFoot + float3(0.0, \(Firelight.height), 0.0);
    float2 fsCorner = _geometry.texcoords[0];
    float3 fsRight = scn_frame.inverseViewTransform[0].xyz, fsOver = scn_frame.inverseViewTransform[1].xyz;
    float3 fsAt = fsHeart + (fsRight * fsCorner.x + fsOver * fsCorner.y) * 2.6;
    float fsT = fireClock.x + fsFoot.x + fsFoot.z;
    float fsFlicker = 0.90 + 0.06 * sin(fsT * 9.1) + 0.04 * sin(fsT * 15.7);
    out.fsHalo = float4(fsCorner, fsAt.y - fsFoot.y, fireEye.w * fsFlicker * \(howBig) * smoothstep(1.4, 4.2, distance(fireEye.xyz, fsHeart)));
    _geometry.position.xyz = (scn_node.inverseModelTransform * float4(fsAt, 1.0)).xyz;
    """

    static let glow = """
    #pragma transparent
    #pragma body
    float fsIn = saturate(1.0 - length(in.fsHalo.xy));
    // Gone before it gets down to the ground, or there would be a line where the
    // card goes into it.
    float fsLit = (0.35 * fsIn * fsIn + 0.65 * pow(fsIn, 5.0)) * smoothstep(0.0, 0.8, in.fsHalo.z) * in.fsHalo.w;
    _output.color = float4(float3(0.25, 0.10, 0.027) * fsLit, 0.0);
    """

    static let smokeShape = """
    #pragma arguments
    \(fireArguments)
    #pragma varyings
    float4 fsPuff;
    #pragma body
    float3 fsFoot = scn_node.modelTransform[3].xyz;
    float2 fsCorner = _geometry.texcoords[0];
    float3 fsSeed = _geometry.normal;
    float fsLife = fract(fireClock.x / 17.0 + fsSeed.x);
    float fsHigh = 0.75 + 17.0 * pow(fsLife, 0.86);
    float3 fsUp = float3(sin(fsSeed.y * 30.0 + fsLife * 4.0) * 0.5 * fsLife, fsHigh, cos(fsSeed.z * 30.0 + fsLife * 3.0) * 0.5 * fsLife);
    fsUp.xz += float2(0.86, -0.51) * pow(fsLife, 1.6) * 6.5 * fireClock.w;
    float fsBig = \(howBig), fsSize = (0.34 + 3.6 * fsLife) * fsBig;
    // Nothing has come off it since it went out. How long ago that is is how much narrower
    // than high it is drawn.
    if (fsLife * fsBig < fsBig - length(scn_node.modelTransform[0].xyz)) { fsSize = 0.0; }
    float3 fsAt = fsFoot + fsUp * fsBig;
    float fsTurn = fsSeed.y * 6.28 + fsLife * (fsSeed.z - 0.5) * 3.0;
    float2 fsC = float2(fsCorner.x * cos(fsTurn) - fsCorner.y * sin(fsTurn), fsCorner.x * sin(fsTurn) + fsCorner.y * cos(fsTurn));
    // Just off the flames it goes up as a thread, or there would be sky between one puff
    // and the next.
    float fsLong = mix(2.4, 1.0, smoothstep(0.0, 0.4, fsLife));
    float3 fsRight = scn_frame.inverseViewTransform[0].xyz, fsOver = scn_frame.inverseViewTransform[1].xyz;
    fsAt += (fsRight * fsC.x + fsOver * fsC.y * fsLong) * fsSize;
    out.fsPuff = float4(fsCorner, fsLife, fsSeed.y);
    _geometry.position.xyz = (scn_node.inverseModelTransform * float4(fsAt, 1.0)).xyz;
    """

    static let smoke = """
    #pragma transparent
    #pragma arguments
    float4 fireClock;
    float4 smokeColor;
    texture2d<float> fireNoise;
    #pragma body
    constexpr sampler fsCurl(filter::linear, mip_filter::linear, address::repeat);
    float fsLife = in.fsPuff.z;
    float2 fsAt = in.fsPuff.xy * 0.13 + in.fsPuff.w * 5.0;
    float fsWisp = fireNoise.sample(fsCurl, fsAt + float2(0.0, -fireClock.x * 0.006)).r * 0.6
        + fireNoise.sample(fsCurl, fsAt * 2.3 + float2(fireClock.x * 0.009, 0.3)).g * 0.4;
    // Thickest in the middle, eaten into by the air, and more so the longer it has been
    // up. At the edge of the card there is nothing left to eat, or it would be cut off
    // there in a straight line.
    float fsThick = saturate(1.0 - dot(in.fsPuff.xy, in.fsPuff.xy));
    float fsSoft = saturate(fsThick * fsThick * 1.25 - (1.0 - fsWisp) * mix(0.75, 1.15, fsLife));
    float fsA = fsSoft * 0.36 * smoothstep(0.0, 0.10, fsLife) * pow(1.0 - fsLife, 1.3) * fireClock.y;
    float3 fsC = smokeColor.rgb + float3(1.0, 0.42, 0.14) * 0.30 * exp(-fsLife * 38.0) * fireClock.z;
    _output.color = float4(fsC * fsA, fsA);
    """

    // MARK: - Fresh water

    /// A spring: a pool a step across, clear over its own pebbles at the edge
    /// and dark in the middle, with rings going out from where it wells up, the
    /// sky and the trees lying on it, and wet earth round the outside.
    static let pool = """
    #pragma transparent
    #pragma arguments
    \(airArguments)
    \(firelightArguments)
    float4 poolLight;
    texture2d<float> poolRipples;
    texture2d<float> poolNoise;
    #pragma declaration
    \(sky)
    \(firelight)
    #pragma body
    float3 world = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float3 eye = scn_frame.inverseViewTransform[3].xyz;
    float3 v = normalize(eye - world);
    float2 q = in.fsPool;
    float t = poolLight.w;
    float r = length(q);
    float2 ragged = poolNoise.sample(fsRepeat, world.xz * 0.21).rg - 0.5;
    float rim = r + ragged.x * 0.42 + (poolNoise.sample(fsRepeat, world.xz * 0.9).g - 0.5) * 0.12;
    float water = smoothstep(1.0, 0.965, rim);
    float mud = smoothstep(1.34, 1.0, rim) * (1.0 - water) * 0.70;
    float deep = smoothstep(1.0, 0.18, rim);

    float2 r1 = poolRipples.sample(fsRepeat, world.xz * 0.52 + t * float2(0.017, 0.011)).xy * 2.0 - 1.0;
    float2 r2 = poolRipples.sample(fsRepeat, world.xz * 0.95 - t * float2(0.021, -0.013)).xy * 2.0 - 1.0;
    float2 well = q - float2(0.18, -0.12);
    float far = length(well);
    float2 rings = well / max(far, 0.02) * cos(far * 30.0 - t * 4.6) * exp(-far * 2.6) * 0.20;
    float2 slope = (r1 + r2) * 0.075 + rings;
    float3 n = normalize(float3(-slope.x, 1.0, -slope.y));

    // The bed, seen through moving water, and the light the ripples gather on it.
    float2 below = world.xz - v.xz / max(v.y, 0.25) * deep * 0.22 + slope * 0.35;
    float pebble = poolNoise.sample(fsRepeat, below * 1.15).g, grit = poolNoise.sample(fsRepeat, below * 3.1).r;
    float3 bed = mix(float3(0.055, 0.043, 0.028), float3(0.150, 0.124, 0.082), smoothstep(0.34, 0.70, pebble)) * (0.78 + 0.44 * grit);
    float gather = pow(saturate(1.0 - 1.5 * abs(r1.x + r2.y)), 5.0);
    bed *= 1.0 + 0.9 * gather * skySun.w * saturate(skySun.y * 2.0);
    float3 under = bed * exp(-deep * float3(3.0, 1.55, 1.75)) + float3(0.004, 0.017, 0.014) * deep, body = under * poolLight.rgb;

    // Low down, what lies on the water is the trees; higher up, the sky.
    float mirror = 0.045 + 0.955 * pow(1.0 - saturate(dot(n, v)), 3.6);
    float3 up = reflect(-v, n);
    up.y = abs(up.y) + 0.02;
    float3 above = fsAir(normalize(up), skySun, skyZenith, skyHorizon, skyGlow);
    float leafy = poolNoise.sample(fsRepeat, up.xz * 0.55 + 0.3).r;
    above = mix(float3(0.028, 0.040, 0.014) * poolLight.rgb, above, smoothstep(0.30, 0.62, up.y + (leafy - 0.5) * 0.9));
    float glint = pow(saturate(dot(normalize(up), skySun.xyz)), 220.0) * 3.0 * skySun.w;
    float3 c = mix(body, above * 0.95, mirror) + skyGlow.rgb * glint;
    // A bright thread where the water meets the bank.
    c += above * 0.10 * smoothstep(0.90, 0.98, rim) * water;

    float a = water * mix(0.80, 1.0, smoothstep(1.0, 0.86, rim));
    float3 earth = float3(0.030, 0.022, 0.014);
    c = c * a + earth * poolLight.rgb * mud;
    a += mud;
    float3 lit = fsByFire(world, n, v, mix(earth, under, water), mix(0.55, 0.16, water), 0.0, fires);
    c = fsDistance(fsWithFire(c / max(a, 0.01), lit, outdoorLook.x), world, eye, skySun, skyZenith, skyHorizon, skyGlow) * a;
    _output.color = float4(c, a);
    """

    static let poolShape = """
    #pragma varyings
    float2 fsPool;
    #pragma body
    out.fsPool = _geometry.texcoords[0];
    """
}
